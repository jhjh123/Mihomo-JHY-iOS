// 内核包装层的 Go 模块定义
// 接入真内核后在这里加 require github.com/metacubex/mihomo
// 再由 build-core.sh 用 go mod edit -replace 指到本地源码
module github.com/jianghu/mihomojhy-ios

go 1.22
