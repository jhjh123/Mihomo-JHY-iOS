// 内核包装层（骨架）：被 gomobile bind 编成 Mihomo.xcframework，供隧道扩展调用
//
// 现在这一版只做两件事：
//  1. 把「开始/停止」这两个入口留给 Swift（签名固定，避免每次改 Go 都要改 Swift）
//  2. 把调用写进日志文件，便于在 App 里看到内核到底有没有被调起来
//
// 真正的 mihomo 启动代码要在 Mac 上按你用的 mihomo 版本补，见 docs/02-内核集成.md
package mihomo

import (
	"fmt"
	"os"
	"time"
)

var logFile *os.File
var startedAt time.Time

// StartTun 由隧道扩展调用：tunFD 是 iOS 给的 utun 文件描述符
// 返回 error 时 gomobile 会把它抛成 Swift 的 throws
func StartTun(tunFD int32, configPath string, logPath string) error {
	openLog(logPath)
	logf("StartTun called: fd=%d config=%s", tunFD, configPath)
	logf("骨架模式：内核尚未接入，隧道已建立但不转发流量")
	return nil
}

// StopTun 由隧道扩展在 stopTunnel 时调用
func StopTun() {
	logf("StopTun called, uptime=%s", time.Since(startedAt).Round(time.Second))
	if logFile != nil {
		_ = logFile.Close()
		logFile = nil
	}
}

// Version 给界面显示用，接入真内核后改成 mihomo 的版本号
func Version() string {
	return "skeleton-0.1"
}

// ---------- 内部工具 ----------

// openLog 打开日志文件（追加写）；扩展里没有 stdout，只能写文件
func openLog(path string) {
	if path == "" {
		return
	}
	f, err := os.OpenFile(path, os.O_CREATE|os.O_WRONLY|os.O_APPEND, 0o644)
	if err != nil {
		return
	}
	logFile = f
	startedAt = time.Now()
}

// logf 带时间戳写一行日志
func logf(format string, args ...any) {
	if logFile == nil {
		return
	}
	line := time.Now().Format("2006-01-02 15:04:05") + " [ios] " + fmt.Sprintf(format, args...) + "\n"
	_, _ = logFile.WriteString(line)
}
