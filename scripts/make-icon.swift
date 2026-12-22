// Draws the app icon. Run from the project folder:
//   swift scripts/make-icon.swift Unsaid/Fonts/InstrumentSerif-Regular.ttf Unsaid/Assets.xcassets/AppIcon.appiconset/icon-1024.png
import AppKit
import CoreText
let fontURL = URL(fileURLWithPath: CommandLine.arguments[1])
CTFontManagerRegisterFontsForURL(fontURL as CFURL, .process, nil)
let S: CGFloat = 1024
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1024, pixelsHigh: 1024, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let ctx = NSGraphicsContext.current!.cgContext
// background: soft radial glow over near-black
NSColor(calibratedRed: 0.047, green: 0.047, blue: 0.051, alpha: 1).setFill()
ctx.fill(CGRect(x: 0, y: 0, width: S, height: S))
let glow = NSGradient(colors: [NSColor(white: 0.2, alpha: 1), NSColor(white: 0.05, alpha: 1)])!
glow.draw(in: NSBezierPath(rect: CGRect(x: 0, y: 0, width: S, height: S)), relativeCenterPosition: NSPoint(x: 0, y: 0.6))
// The same yellow and blue as the team colors.
func rgb(_ hex: Int) -> NSColor {
  NSColor(srgbRed: CGFloat(hex >> 16) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
}
func card(_ center: CGPoint, _ angle: CGFloat, fill: NSColor, stroke: NSColor) {
  ctx.saveGState()
  ctx.translateBy(x: center.x, y: center.y)
  ctx.rotate(by: angle * .pi / 180)
  let r = CGRect(x: -270, y: -340, width: 540, height: 680)
  let p = NSBezierPath(roundedRect: r, xRadius: 64, yRadius: 64)
  let sh = NSShadow(); sh.shadowColor = NSColor(white: 0, alpha: 0.6); sh.shadowBlurRadius = 40; sh.shadowOffset = NSSize(width: 0, height: -16); sh.set()
  fill.setFill(); p.fill()
  NSShadow().set()
  stroke.setStroke(); p.lineWidth = 20; p.stroke()
  ctx.restoreGState()
}
// Placed so the two cards together sit in the middle of the icon.
let front = CGPoint(x: 454, y: 537)
card(CGPoint(x: 554, y: 493), -10, fill: rgb(0x1c1c20), stroke: rgb(0x6fd3ff))
card(front, 6, fill: rgb(0x121212), stroke: rgb(0xffec73))
ctx.saveGState()
ctx.translateBy(x: front.x, y: front.y); ctx.rotate(by: 6 * .pi / 180)
let font = NSFont(name: "InstrumentSerif-Regular", size: 520)!
let s = NSAttributedString(string: "U", attributes: [.font: font, .foregroundColor: NSColor.white])
let b = s.size()
s.draw(at: NSPoint(x: -b.width / 2, y: -b.height / 2 + 20))
ctx.restoreGState()
NSGraphicsContext.current!.flushGraphics()
let ci = CIImage(bitmapImageRep: rep)!
let out = NSBitmapImageRep(ciImage: ci)
let cg = out.cgImage!
let ctx2 = CGContext(data: nil, width: 1024, height: 1024, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
ctx2.draw(cg, in: CGRect(x: 0, y: 0, width: 1024, height: 1024))
let flat = NSBitmapImageRep(cgImage: ctx2.makeImage()!)
try! flat.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[2]))
