import AppKit
import Foundation
import ScreenSaver

// 只加载已构建的插件并检查入口，不启动屏保，不读取用户图库。
guard CommandLine.arguments.count == 2, let bundle = Bundle(path: CommandLine.arguments[1]) else {
    print("没有找到屏保包")
    exit(1)
}
try bundle.loadAndReturnError()
guard let cls = bundle.principalClass, cls is ScreenSaverView.Type,
      NSStringFromClass(cls) == bundle.infoDictionary?["NSPrincipalClass"] as? String else {
    print("屏保入口类无效")
    exit(1)
}
print("已验证屏保入口 \(NSStringFromClass(cls))")
