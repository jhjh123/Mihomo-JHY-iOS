这里放自己编出来的 Mihomo.xcframework（scripts/build-core.sh 的产物）。

放进来之后还要在 Xcode 里挂上（project.yml 故意不声明，因为文件不存在时
Xcode 会直接报 "There is no XCFramework found"，optional 也挡不住）：

1) 打开 MihomoJHY.xcodeproj
2) 把 Frameworks/Mihomo.xcframework 拖进工程导航区
3) 选中 MihomoJHY target → General → Frameworks, Libraries… → 确认是 Do Not Embed
4) 选中 PacketTunnel target → 同样加一次，也是 Do Not Embed
5) 代码里 #if canImport(Mihomo) 的分支会自动生效
