import Flutter
import PDFKit
import UIKit

private let ruleGap: CGFloat = 300
private let ruleMargin: CGFloat = 600
private let gridGap: CGFloat = 250
private let dotGap: CGFloat = 250
private let ruleWidth: CGFloat = 4
private let dotRadius: CGFloat = 7
private let maxRender = 4096
private let ruleColor = UIColor(red: 0xD9 / 255.0, green: 0xD6 / 255.0, blue: 0xD0 / 255.0, alpha: 1)

private enum PdfFailure: Error {
  case locked
  case broken
}

final class PdfChannel {
  private let channel: FlutterMethodChannel
  private let worker = DispatchQueue(label: "taskpulse.pdf")
  private var openPath: String?
  private var document: PDFDocument?

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "taskpulse/pdf", binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, result in self?.handle(call, result) }
  }

  private func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    guard ["pages", "render", "export"].contains(call.method) else { return result(FlutterMethodNotImplemented) }
    let args = call.arguments as? [String: Any] ?? [:]
    worker.async { [weak self] in
      guard let self = self else { return }
      let reply: Any?
      do {
        reply = try self.run(call.method, args)
      } catch PdfFailure.locked {
        reply = FlutterError(code: "locked", message: nil, details: nil)
      } catch {
        reply = FlutterError(code: "broken", message: nil, details: nil)
      }
      DispatchQueue.main.async { result(reply) }
    }
  }

  private func run(_ method: String, _ args: [String: Any]) throws -> Any? {
    switch method {
    case "pages":
      return try pageSizes(text(args["path"]))
    case "render":
      return try render(text(args["path"]), int(args["page"]), int(args["width"]))
    default:
      return try export(text(args["out"]), args["pages"] as? [Any] ?? [])
    }
  }

  private func text(_ value: Any?) throws -> String {
    guard let s = value as? String, !s.isEmpty else { throw PdfFailure.broken }
    return s
  }

  private func int(_ value: Any?) -> Int { (value as? NSNumber)?.intValue ?? 0 }

  private func number(_ value: Any?, _ fallback: CGFloat) -> CGFloat {
    guard let n = value as? NSNumber else { return fallback }
    return CGFloat(n.doubleValue)
  }

  private func documentFor(_ path: String) throws -> PDFDocument {
    if path == openPath, let doc = document { return doc }
    document = nil
    openPath = nil
    guard let doc = PDFDocument(url: URL(fileURLWithPath: path)) else { throw PdfFailure.broken }
    if doc.isLocked { throw PdfFailure.locked }
    document = doc
    openPath = path
    return doc
  }

  private func pageSize(_ page: PDFPage) -> CGSize {
    let box = page.bounds(for: .cropBox)
    return page.rotation % 180 != 0 ? CGSize(width: box.height, height: box.width) : box.size
  }

  private func pageSizes(_ path: String) throws -> [[Int]] {
    let doc = try documentFor(path)
    return (0..<doc.pageCount).compactMap { i in
      guard let page = doc.page(at: i) else { return nil }
      let size = pageSize(page)
      return [Int(size.width.rounded()), Int(size.height.rounded())]
    }
  }

  private func drawPage(_ page: PDFPage, in cg: CGContext, width: CGFloat, height: CGFloat) {
    let size = pageSize(page)
    guard size.width > 0, size.height > 0 else { return }
    cg.saveGState()
    cg.translateBy(x: 0, y: height)
    cg.scaleBy(x: width / size.width, y: -height / size.height)
    page.draw(with: .cropBox, to: cg)
    cg.restoreGState()
  }

  private func render(_ path: String, _ index: Int, _ width: Int) throws -> FlutterStandardTypedData? {
    let doc = try documentFor(path)
    guard index >= 0, index < doc.pageCount, let page = doc.page(at: index) else { return nil }
    let size = pageSize(page)
    let w = min(maxRender, max(1, width))
    let h = min(maxRender, max(1, Int((CGFloat(w) * size.height / max(1, size.width)).rounded())))
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    format.opaque = true
    let bounds = CGRect(x: 0, y: 0, width: w, height: h)
    let image = UIGraphicsImageRenderer(size: bounds.size, format: format).image { ctx in
      UIColor.white.setFill()
      ctx.fill(bounds)
      drawPage(page, in: ctx.cgContext, width: bounds.width, height: bounds.height)
    }
    guard let png = image.pngData() else { throw PdfFailure.broken }
    return FlutterStandardTypedData(bytes: png)
  }

  private func export(_ out: String, _ pages: [Any]) throws -> Bool {
    let sheets = pages.compactMap { $0 as? [String: Any] }
    let first = sheets.first.map { pointsRect($0) } ?? CGRect(x: 0, y: 0, width: 595, height: 842)
    let renderer = UIGraphicsPDFRenderer(bounds: first)
    let data = renderer.pdfData { ctx in
      for page in sheets {
        let rect = pointsRect(page)
        ctx.beginPage(withBounds: rect, pageInfo: [:])
        let cg = ctx.cgContext
        let w = number(page["w"], 5953)
        let h = number(page["h"], 8419)
        UIColor.white.setFill()
        cg.fill(rect)
        cg.saveGState()
        cg.scaleBy(x: rect.width / w, y: rect.height / h)
        drawPdfBackground(cg, page["pdf"] as? [String: Any], w, h)
        drawRules(cg, page["background"] as? String ?? "blank", w, h)
        drawStrokes(cg, page["strokes"] as? [Any] ?? [])
        cg.restoreGState()
      }
    }
    let target = URL(fileURLWithPath: out)
    let part = URL(fileURLWithPath: out + ".part")
    try data.write(to: part, options: .atomic)
    if FileManager.default.fileExists(atPath: target.path) {
      _ = try FileManager.default.replaceItemAt(target, withItemAt: part)
    } else {
      try FileManager.default.moveItem(at: part, to: target)
    }
    return true
  }

  private func pointsRect(_ page: [String: Any]) -> CGRect {
    let w = max(1, (number(page["w"], 5953) / 10).rounded())
    let h = max(1, (number(page["h"], 8419) / 10).rounded())
    return CGRect(x: 0, y: 0, width: w, height: h)
  }

  private func drawPdfBackground(_ cg: CGContext, _ pdf: [String: Any]?, _ w: CGFloat, _ h: CGFloat) {
    guard let path = pdf?["path"] as? String, FileManager.default.fileExists(atPath: path),
      let doc = try? documentFor(path), let page = doc.page(at: int(pdf?["page"]))
    else { return }
    drawPage(page, in: cg, width: w, height: h)
  }

  private func ruleLines(_ length: CGFloat, _ gap: CGFloat) -> [CGFloat] {
    var lines: [CGFloat] = []
    var at = gap
    while at < length {
      lines.append(at)
      at += gap
    }
    return lines
  }

  private func drawRules(_ cg: CGContext, _ background: String, _ w: CGFloat, _ h: CGFloat) {
    cg.saveGState()
    cg.setStrokeColor(ruleColor.cgColor)
    cg.setFillColor(ruleColor.cgColor)
    cg.setLineWidth(ruleWidth)
    switch background {
    case "lines":
      for y in ruleLines(h, ruleGap) { cg.move(to: CGPoint(x: 0, y: y)); cg.addLine(to: CGPoint(x: w, y: y)) }
      cg.move(to: CGPoint(x: ruleMargin, y: 0))
      cg.addLine(to: CGPoint(x: ruleMargin, y: h))
      cg.strokePath()
    case "grid":
      for y in ruleLines(h, gridGap) { cg.move(to: CGPoint(x: 0, y: y)); cg.addLine(to: CGPoint(x: w, y: y)) }
      for x in ruleLines(w, gridGap) { cg.move(to: CGPoint(x: x, y: 0)); cg.addLine(to: CGPoint(x: x, y: h)) }
      cg.strokePath()
    case "dots":
      for y in ruleLines(h, dotGap) {
        for x in ruleLines(w, dotGap) {
          cg.addEllipse(in: CGRect(x: x - dotRadius, y: y - dotRadius, width: dotRadius * 2, height: dotRadius * 2))
        }
      }
      cg.fillPath()
    default:
      break
    }
    cg.restoreGState()
  }

  private func floats(_ value: Any?) -> [CGFloat] {
    guard let typed = value as? FlutterStandardTypedData else {
      return (value as? [NSNumber])?.map { CGFloat($0.doubleValue) } ?? []
    }
    let data = typed.data
    let count = data.count / MemoryLayout<Float32>.size
    var out = [Float32](repeating: 0, count: count)
    _ = out.withUnsafeMutableBytes { data.copyBytes(to: $0) }
    return out.map { CGFloat($0) }
  }

  private func colour(_ value: Any?) -> CGColor {
    let argb = (value as? NSNumber)?.int64Value ?? 0xFF00_0000
    let a = CGFloat((argb >> 24) & 0xFF) / 255
    let r = CGFloat((argb >> 16) & 0xFF) / 255
    let g = CGFloat((argb >> 8) & 0xFF) / 255
    let b = CGFloat(argb & 0xFF) / 255
    return UIColor(red: r, green: g, blue: b, alpha: a).cgColor
  }

  private func drawStrokes(_ cg: CGContext, _ strokes: [Any]) {
    cg.saveGState()
    cg.setLineCap(.round)
    cg.setLineJoin(.round)
    for item in strokes {
      guard let stroke = item as? [String: Any] else { continue }
      let d = floats(stroke["d"])
      if d.count < 7 { continue }
      let colour = colour(stroke["color"])
      if d.count == 7 && d[0] == d[4] && d[1] == d[5] {
        cg.setFillColor(colour)
        let r = d[6] / 2
        cg.fillEllipse(in: CGRect(x: d[0] - r, y: d[1] - r, width: r * 2, height: r * 2))
        continue
      }
      cg.setStrokeColor(colour)
      if stroke["joined"] as? Bool == true {
        cg.beginPath()
        cg.move(to: CGPoint(x: d[0], y: d[1]))
        var at = 0
        while at + 7 <= d.count {
          cg.addQuadCurve(to: CGPoint(x: d[at + 4], y: d[at + 5]), control: CGPoint(x: d[at + 2], y: d[at + 3]))
          at += 7
        }
        cg.setLineWidth(d[6])
        cg.strokePath()
      } else {
        var at = 0
        while at + 7 <= d.count {
          cg.beginPath()
          cg.move(to: CGPoint(x: d[at], y: d[at + 1]))
          cg.addQuadCurve(to: CGPoint(x: d[at + 4], y: d[at + 5]), control: CGPoint(x: d[at + 2], y: d[at + 3]))
          cg.setLineWidth(d[at + 6])
          cg.strokePath()
          at += 7
        }
      }
    }
    cg.restoreGState()
  }
}
