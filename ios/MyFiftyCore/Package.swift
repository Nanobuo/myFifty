// swift-tools-version:5.9
// Logica dell'app (modelli, importi, quote, saldi, statistiche, import/export):
// Swift puro con solo Foundation, testabile anche su Linux.
import PackageDescription

let package = Package(
    name: "MyFiftyCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "MyFiftyCore", targets: ["MyFiftyCore"])],
    targets: [
        .target(name: "MyFiftyCore"),
        .testTarget(name: "MyFiftyCoreTests", dependencies: ["MyFiftyCore"]),
    ]
)
