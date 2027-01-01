import Foundation
import CoreGraphics
import ImageIO

// Generate all macOS 1x and 2x icon representations from the checked-in master.
let here = URL(fileURLWithPath:#filePath).deletingLastPathComponent()
let folder = URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
let url = here.appendingPathComponent("AgentDust.png")
guard let source = CGImageSourceCreateWithURL(url as CFURL,nil),
      let master = CGImageSourceCreateImageAtIndex(source,0,nil),
      master.width == 1024, master.height == 1024 else {
    fatalError("Expected a 1024 × 1024 AgentDust.png")
}
try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
for size in [16,32,128,256,512] {
    for factor in [1,2] {
        let side = size * factor
        let filename = "icon_\(size)x\(size)" + (factor == 2 ? "@2x" : "") + ".png"
        let path = folder.appendingPathComponent(filename)
        let context = CGContext(data:nil,width:side,height:side,bitsPerComponent:8,bytesPerRow:0,
            space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.interpolationQuality = .high
        context.draw(master,in:CGRect(x:0,y:0,width:side,height:side))
        let output = CGImageDestinationCreateWithURL(path as CFURL,"public.png" as CFString,1,nil)!
        CGImageDestinationAddImage(output,context.makeImage()!,nil)
        guard CGImageDestinationFinalize(output) else { fatalError("Could not write "+filename) }
    }
}
