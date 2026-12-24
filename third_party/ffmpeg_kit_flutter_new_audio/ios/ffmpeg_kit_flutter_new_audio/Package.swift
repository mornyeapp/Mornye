// swift-tools-version: 5.9
// The swift-tools-version declares the minimum version of Swift required to build this package.

import PackageDescription

// FFmpeg 9.1 audio prebuilt binaries.
// Each zip contains one combined XCFramework with ios-arm64 (arm64e dropped, #164),
// ios-arm64_x86_64-simulator and macos-arm64_x86_64 slices, each with its dSYM.
// URLs and checksums are regenerated on every native FFmpeg release.
let ffmpegTag = "9.1.1-audio"
let ffmpegBase = "https://github.com/sk3llo/ffmpeg_kit_flutter/releases/download/\(ffmpegTag)"
let ffmpegLibs: [(name: String, checksum: String)] = [
    ("ffmpegkit", "d8f4af2e71ec84ca0c5faf98cb68d54b97e9d27072e8d1abbe79bb94339f027f"),
    ("libavcodec", "1764afa94c73f8f913356750f783b038edf49e06dc8562793d84af31a3c8923e"),
    ("libavdevice", "8b451927e86af27f528bce8008120ad145ba56b308a0cacc6476cf259dc856d7"),
    ("libavfilter", "ddeaab0ee73c166a137c8ef46f9de5b6ec0512e4800dbf558232dd5f45514074"),
    ("libavformat", "e04e9fc7bd56152787096a7dee62be3f3c3640861a786d5b27351b78a707a6c7"),
    ("libavutil", "427958072bce605f73d6521047d14b173f4049a38142d1da49d390cfdbbedcd5"),
    ("libswresample", "e7d8fa4a59613db80dca7cbe3dfbd57ddc22d4a5b66c46c85f3a037e28bd1ab6"),
    ("libswscale", "0b29a8b662eae22291da40bff6ab1ea2f5465722649b3ce073d6a3227a5b9ac1"),
]

let package = Package(
    name: "ffmpeg_kit_flutter_new_audio",
    platforms: [
        .iOS("15.0")
    ],
    products: [
        .library(name: "ffmpeg-kit-flutter-new-audio", targets: ["ffmpeg_kit_flutter_new_audio"])
    ],
    dependencies: [
        .package(name: "FlutterFramework", path: "../FlutterFramework")
    ],
    targets: ffmpegLibs.map { lib in
        .binaryTarget(
            name: lib.name,
            url: "\(ffmpegBase)/\(lib.name).xcframework.zip",
            checksum: lib.checksum
        )
    } + [
        .target(
            name: "ffmpeg_kit_flutter_new_audio",
            dependencies: ffmpegLibs.map { .target(name: $0.name) } + [
                .product(name: "FlutterFramework", package: "FlutterFramework")
            ],
            cSettings: [
                .headerSearchPath("include/ffmpeg_kit_flutter_new_audio")
            ]
        )
    ]
)
