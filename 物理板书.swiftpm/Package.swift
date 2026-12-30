// swift-tools-version: 5.9
import PackageDescription
import AppleProductTypes

let package = Package(
    name:"书圣模拟器",
    platforms:[.iOS("18.0")],
    products:[
        .iOSApplication(
            name:"书圣模拟器",targets:["InkPad"],
            bundleIdentifier:"com.lzy.PhysicsInk.Playground",
            displayVersion:"1.0",bundleVersion:"14",
            appIcon:.asset("AppIcon"),accentColor:.presetColor(.teal),
            supportedDeviceFamilies:[.pad],
            supportedInterfaceOrientations:[.portrait,.landscapeLeft,.landscapeRight,
                .portraitUpsideDown(.when(deviceFamilies:[.pad]))]
        )
    ],
    targets:[.executableTarget(name:"InkPad",path:".",resources:[
        .copy("Assets"),.copy("App/PrivacyInfo.xcprivacy")
    ])]
)
