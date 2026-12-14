// 内核包装层：被 gomobile bind 编成 Mihomo.xcframework，供隧道扩展调用
//
// 关键事实（都对着 v1.19.35 源码确认过）：
//   - mihomo 的 tun 配置里本来就有 file-descriptor 字段（listener/config/tun.go:58）
//   - sing_tun 的 New() 看到 fd != 0 就跳过自己开 socket，直接接管扩展给的 utun
//   - 所以不需要改 mihomo 源码，只要把 fd 写进配置再 ApplyConfig
//
// 边界（iOS 与 Android/Windows 的差别）：
//   - auto-route / auto-detect-interface 必须关掉：iOS 上不允许 App 改路由表，
//     tun 的路由由 NEPacketTunnelNetworkSettings 决定
//   - 内核二进制随 App 编译，运行时不能替换；能热的只有 geo 数据
package mihomo

import (
	"fmt"
	"net/netip"
	"os"
	"sync"
	"time"

	"github.com/metacubex/mihomo/common/observable"
	"github.com/metacubex/mihomo/constant"
	"github.com/metacubex/mihomo/hub/executor"
	"github.com/metacubex/mihomo/log"
)

var (
	mu        sync.Mutex
	running   bool
	logSub    observable.Subscription[log.Event]
	logFile   *os.File
	startedAt time.Time
)

// 与 Swift 侧 TunParams 必须完全一致，否则报文进得来出不去
const (
	tunAddress = "172.19.0.2/30"
	tunMTU     = 1500
)

// SetHomeDir 指定 mihomo 的工作目录：geoip.dat / geosite.dat / cache 都在这下面
// 必须在 StartTun 之前调用
func SetHomeDir(dir string) {
	constant.SetHomeDir(dir)
}

// StartTun 启动内核并接管 tunFD
//   - tunFD：iOS 给的 utun 文件描述符（从 packetFlow 的 socket.fileDescriptor 拿）
//   - configPath：config.yaml 绝对路径
//   - logPath：日志文件绝对路径（扩展没有 stdout，只能写文件）
func StartTun(tunFD int32, configPath string, logPath string) error {
	mu.Lock()
	defer mu.Unlock()

	if running {
		return fmt.Errorf("内核已在运行")
	}
	if tunFD <= 0 {
		return fmt.Errorf("tun 文件描述符无效：%d", tunFD)
	}

	buf, err := os.ReadFile(configPath)
	if err != nil {
		return fmt.Errorf("读配置失败：%v", err)
	}

	cfg, err := executor.ParseWithBytes(buf)
	if err != nil {
		return fmt.Errorf("解析配置失败：%v", err)
	}

	// 覆盖 tun 段：fd 用扩展给的，路由/DNS 相关按 iOS 的约束改
	t := cfg.General.Tun
	t.Enable = true
	t.FileDescriptor = int(tunFD)
	t.AutoRoute = false
	t.AutoDetectInterface = false
	t.MTU = tunMTU
	t.Inet4Address = []netip.Prefix{netip.MustParsePrefix(tunAddress)}
	t.Inet6Address = nil
	if t.Stack == 0 { // 0 = TunGvisor，纯 Go 栈，不依赖系统路由
		t.Stack = constant.TunGvisor
	}
	if len(t.DNSHijack) == 0 {
		t.DNSHijack = []string{"any:53"}
	}
	cfg.General.Tun = t

	// 日志：先开文件，再订阅内核日志事件，逐行落盘
	openLog(logPath)
	log.SetLevel(log.INFO)

	executor.ApplyConfig(cfg, true)

	running = true
	startedAt = time.Now()
	logf("内核已启动 v%s：fd=%d tun=%s mtu=%d", constant.Version, tunFD, tunAddress, tunMTU)
	return nil
}

// StopTun 停内核：摘掉所有 listener、关掉日志
func StopTun() {
	mu.Lock()
	defer mu.Unlock()

	if !running {
		return
	}
	logf("正在停止内核，已运行 %s", time.Since(startedAt).Round(time.Second))
	executor.Shutdown()
	closeLog()
	running = false
}

// Version 给界面显示
func Version() string {
	return constant.Version
}

// IsRunning 给界面显示
func IsRunning() bool {
	mu.Lock()
	defer mu.Unlock()
	return running
}

// ---------- 内部工具 ----------

// openLog 打开日志文件并把内核日志接到文件
func openLog(path string) {
	if path == "" {
		return
	}
	f, err := os.OpenFile(path, os.O_CREATE|os.O_WRONLY|os.O_APPEND, 0o644)
	if err != nil {
		return
	}
	logFile = f

	// 订阅内核日志：设置页读到的就是这个文件
	sub := log.Subscribe()
	logSub = sub
	go func() {
		for ev := range sub {
			logf("[%s] %s", ev.LogLevel.String(), ev.Payload)
		}
	}()
}

func closeLog() {
	if logSub != nil {
		log.UnSubscribe(logSub)
		logSub = nil
	}
	if logFile != nil {
		_ = logFile.Close()
		logFile = nil
	}
}

// logf 带时间戳写一行日志（不依赖内核的 logrus，避免写文件与 stdout 打架）
func logf(format string, args ...any) {
	if logFile == nil {
		return
	}
	line := time.Now().Format("2006-01-02 15:04:05") + " [ios] " + fmt.Sprintf(format, args...) + "\n"
	_, _ = logFile.WriteString(line)
}
