//
//  Chart.swift
//  Kit
//
//  Created by Serhiy Mytrovtsiy on 17/04/2020.
//  Using Swift 5.0.
//  Running on macOS 10.15.
//
//  Copyright © 2020 Serhiy Mytrovtsiy. All rights reserved.
//

import Cocoa

public struct circle_segment {
    public let value: Double
    public var color: NSColor
    
    public init(value: Double, color: NSColor) {
        self.value = value
        self.color = color
    }
}

internal func scaleValue(scale: Scale = .linear, value: Double, maxValue: Double, zeroValue: Double, maxHeight: CGFloat, limit: Double) -> CGFloat {
    var value = value
    if scale == .none && value > 1 && maxValue != 0 {
        value /= maxValue
    }
    var localMaxValue = maxValue
    var y = value * maxHeight
    
    switch scale {
    case .square:
        if value > 0 {
            value = sqrt(value)
        }
        if localMaxValue > 0 {
            localMaxValue = sqrt(maxValue)
        }
    case .cube:
        if value > 0 {
            value = cbrt(value)
        }
        if localMaxValue > 0 {
            localMaxValue = cbrt(maxValue)
        }
    case .logarithmic:
        if value > 0 {
            value = log(value/zeroValue)
        }
        if localMaxValue > 0 {
            localMaxValue = log(maxValue/zeroValue)
        }
    case .fixed:
        if value > limit {
            value = limit
        }
        localMaxValue = limit
    default: break
    }
    
    if value < 0 {
        value = 0
    }
    if localMaxValue <= 0 {
        localMaxValue = 1
    }
    
    if scale != .none {
        y = (maxHeight * value)/localMaxValue
    }
    
    return y
}

private func drawToolTip(_ frame: NSRect, _ point: CGPoint, _ size: CGSize, value: String, subtitle: String? = nil) {
    guard !value.isEmpty else { return }
    
    let style = NSMutableParagraphStyle()
    style.alignment = .left
    var position: CGPoint = point
    let textHeight: CGFloat = subtitle != nil ? 22 : 12
    let valueOffset: CGFloat = subtitle != nil ? 11 : 1
    
    position.x = max(frame.origin.x, min(position.x, frame.origin.x + frame.size.width - size.width))
    position.y = max(frame.origin.y, min(position.y, frame.origin.y + frame.size.height - textHeight - 2))
    
    if position.x + size.width > frame.size.width+frame.origin.x {
        position.x = point.x - size.width
        style.alignment = .right
    }
    if position.y + textHeight > size.height {
        position.y = point.y - textHeight - 20
    }
    if position.y < 2 {
        position.y = 2
    }
    
    let box = NSBezierPath(roundedRect: NSRect(x: position.x-3, y: position.y-2, width: size.width, height: textHeight+2), xRadius: 2, yRadius: 2)
    NSColor.gray.setStroke()
    box.stroke()
    (isDarkMode ? NSColor.black : NSColor.white).withAlphaComponent(0.8).setFill()
    box.fill()
    
    var attributes = [
        NSAttributedString.Key.font: NSFont.systemFont(ofSize: 12, weight: .regular),
        NSAttributedString.Key.foregroundColor: isDarkMode ? NSColor.white : NSColor.textColor
    ]
    var rect = CGRect(x: position.x, y: position.y+valueOffset, width: size.width, height: 12)
    var str = NSAttributedString.init(string: value, attributes: attributes)
    str.draw(with: rect)
    
    if let subtitle {
        attributes[NSAttributedString.Key.font] = NSFont.systemFont(ofSize: 9, weight: .medium)
        attributes[NSAttributedString.Key.foregroundColor] = (isDarkMode ? NSColor.white : NSColor.textColor).withAlphaComponent(0.7)
        rect = CGRect(x: position.x, y: position.y, width: size.width-8, height: 9)
        str = NSAttributedString.init(string: subtitle, attributes: attributes)
        str.draw(with: rect)
    }
}

public struct MovingAverageConfig {
    public let window: Int
    public let color: NSColor
    public init(window: Int, color: NSColor) {
        self.window = window
        self.color = color
    }
}

public class LineChartView: NSView {
    public var id: String = UUID().uuidString
    
    private let dateFormatter = DateFormatter()
    private var queue: DispatchQueue = DispatchQueue(label: "eu.exelban.Stats.charts.line", attributes: .concurrent)
    
    public var points: [DoubleValue?]
    public var shadowPoints: [DoubleValue?] = []
    public var transparent: Bool = true
    public var flipY: Bool = false
    public var minMax: Bool = false
    public var color: NSColor
    public var suffix: String
    public var toolTipFunc: ((DoubleValue) -> String)?
    public var isTooltipEnabled: Bool = true
    public var showGrid: Bool = false
    public var movingAverageWindow: Int = 0
    public var movingAverageWindows: [MovingAverageConfig] = []

    private var scale: Scale
    private var fixedScale: Double
    private var zeroValue: Double
    
    private var cursor: NSPoint? = nil
    private var stop: Bool = false
    
    public init(frame: NSRect, num: Int, suffix: String = "%", color: NSColor = .controlAccentColor, scale: Scale = .none, fixedScale: Double = 1, zeroValue: Double = 0.01) {
        self.points = Array(repeating: nil, count: max(num, 1))
        self.suffix = suffix
        self.color = color
        self.scale = scale
        self.fixedScale = fixedScale
        self.zeroValue = zeroValue
        
        super.init(frame: frame)
        
        self.dateFormatter.dateFormat = "dd/MM HH:mm:ss"
        
        self.addTrackingArea(NSTrackingArea(
            rect: CGRect(x: 0, y: 0, width: self.frame.width, height: self.frame.height),
            options: [
                .activeAlways,
                .mouseEnteredAndExited,
                .mouseMoved,
                .inVisibleRect
            ],
            owner: self, userInfo: nil
        ))
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    public override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        
        var originalPoints: [DoubleValue?] = []
        var shadowPoints: [DoubleValue?] = []
        var transparent: Bool = true
        var flipY: Bool = false
        var minMax: Bool = false
        var color: NSColor = .controlAccentColor
        var suffix: String = "%"
        var toolTipFunc: ((DoubleValue) -> String)?
        var isTooltipEnabled: Bool = true
        self.queue.sync {
            originalPoints = self.points
            shadowPoints = self.shadowPoints
            transparent = self.transparent
            flipY = self.flipY
            minMax = self.minMax
            color = self.color
            suffix = self.suffix
            toolTipFunc = self.toolTipFunc
            isTooltipEnabled = self.isTooltipEnabled
        }
        
        let points = stop ? shadowPoints : originalPoints
        guard let context = NSGraphicsContext.current?.cgContext, !points.isEmpty else { return }
        context.setShouldAntialias(true)
        context.interpolationQuality = .high
        let maxValue = points.compactMap { $0 }.max() ?? 0
        
        let lineColor: NSColor = color
        var gradientColor: NSColor = color.withAlphaComponent(0.5)
        if !transparent {
            gradientColor = color.withAlphaComponent(0.8)
        }
        let gradient = NSGradient(colorsAndLocations:
            (gradientColor.withAlphaComponent(0.0), 0.0),
            (gradientColor.withAlphaComponent(0.3), 0.4),
            (gradientColor.withAlphaComponent(0.6), 1.0)
        )
        
        let offset: CGFloat = 1 / (NSScreen.main?.backingScaleFactor ?? 1)
        let height: CGFloat = self.frame.height - offset
        let xRatio: CGFloat = self.frame.width / CGFloat(points.count-1)
        let zero: CGFloat = flipY ? self.frame.height : 0

        if showGrid {
            NSColor.tertiaryLabelColor.withAlphaComponent(0.15).set()
            for fraction in [0.25, 0.5, 0.75] as [CGFloat] {
                let gridY = height * fraction
                let gridPath = NSBezierPath()
                gridPath.move(to: CGPoint(x: dirtyRect.origin.x, y: gridY))
                gridPath.line(to: CGPoint(x: dirtyRect.origin.x + self.frame.width, y: gridY))
                gridPath.setLineDash([2, 4], count: 2, phase: 0)
                gridPath.lineWidth = offset
                gridPath.stroke()
            }
        }

        var lines: [[CGPoint]] = []
        var line: [CGPoint] = []
        var list: [(value: DoubleValue, point: CGPoint)] = []
        
        for (i, v) in points.enumerated() {
            guard let v else {
                if !line.isEmpty {
                    lines.append(line)
                    line = []
                }
                continue
            }
            
            var y = scaleValue(scale: scale, value: v.value, maxValue: maxValue, zeroValue: zeroValue, maxHeight: height, limit: fixedScale)
            if flipY {
                y = height - y
            }
            
            let point = CGPoint(
                x: (CGFloat(i) * xRatio) + dirtyRect.origin.x,
                y: y
            )
            line.append(point)
            list.append((value: v, point: point))
        }
        if lines.isEmpty && !line.isEmpty {
            lines.append(line)
        }
        
        var path = NSBezierPath()
        for linePoints in lines {
            if linePoints.count == 1 {
                path = NSBezierPath(ovalIn: CGRect(x: linePoints[0].x-offset, y: linePoints[0].y-offset, width: 1, height: 1))
                lineColor.set()
                path.stroke()
                gradientColor.set()
                path.fill()
                continue
            }
            
            path = smoothPath(from: linePoints)

            context.saveGState()
            context.setShadow(offset: .zero, blur: 4.0, color: lineColor.withAlphaComponent(isDarkMode ? 0.6 : 0.35).cgColor)
            lineColor.set()
            path.lineWidth = offset * 2
            path.stroke()
            context.restoreGState()

            lineColor.set()
            path.lineWidth = offset
            path.stroke()
            
            path = path.copy() as! NSBezierPath
            path.line(to: CGPoint(x: linePoints[linePoints.count-1].x, y: zero))
            path.line(to: CGPoint(x: linePoints[0].x, y: zero))
            path.close()
            if let gradient {
                gradient.draw(in: path, angle: 90)
            } else {
                gradientColor.set()
                path.fill()
            }

            var maConfigs = movingAverageWindows
            if maConfigs.isEmpty && movingAverageWindow > 0 {
                let maColor = lineColor.blended(withFraction: 0.3, of: .white) ?? lineColor
                maConfigs = [MovingAverageConfig(window: movingAverageWindow, color: maColor)]
            }
            for (idx, maConfig) in maConfigs.enumerated() {
                guard linePoints.count > maConfig.window else { continue }
                var maPoints: [CGPoint] = []
                for i in 0..<linePoints.count {
                    let start = max(0, i - maConfig.window + 1)
                    let slice = linePoints[start...i]
                    let avgY = slice.map(\.y).reduce(0, +) / CGFloat(slice.count)
                    maPoints.append(CGPoint(x: linePoints[i].x, y: avgY))
                }
                let maPath = smoothPath(from: maPoints)
                let maColor = maConfig.color
                let lineWidthMultiplier: CGFloat = CGFloat(maConfigs.count - idx + 1)

                context.saveGState()
                context.setShadow(offset: .zero, blur: 3.0, color: maColor.withAlphaComponent(isDarkMode ? 0.5 : 0.3).cgColor)
                maColor.withAlphaComponent(0.9).set()
                maPath.lineWidth = offset * (lineWidthMultiplier + 1)
                maPath.stroke()
                context.restoreGState()

                maColor.set()
                maPath.lineWidth = offset * lineWidthMultiplier
                maPath.stroke()
            }
        }
        
        if minMax {
            let stringAttributes = [
                NSAttributedString.Key.font: NSFont.systemFont(ofSize: 9, weight: .light),
                NSAttributedString.Key.foregroundColor: isDarkMode ? NSColor.white : NSColor.textColor,
                NSAttributedString.Key.paragraphStyle: NSMutableParagraphStyle()
            ]
            
            var str: String = ""
            let flatList = originalPoints.map{ $0?.value ?? 0 }
            if let value = flatList.max() {
                str = toolTipFunc != nil ? toolTipFunc!(DoubleValue(value)) : "\(Int(value.rounded(toPlaces: 2) * 100))\(suffix)"
            }
            let textWidth = str.widthOfString(usingFont: stringAttributes[NSAttributedString.Key.font] as! NSFont)
            let y = flipY ? 1 : height - 9
            let rect = CGRect(x: 1, y: y, width: textWidth, height: 8)
            NSAttributedString.init(string: str, attributes: stringAttributes).draw(with: rect)
        }
        
        if isTooltipEnabled, let p = self.cursor, !list.isEmpty {
            guard p.y <= height else { return }
            
            let overPoints = list.filter { $0.point.x >= p.x }
            let underPoints = list.filter { $0.point.x <= p.x }
            
            if let over = overPoints.min(by: { $0.point.x < $1.point.x }), let under = underPoints.max(by: { $0.point.x < $1.point.x }) {
                let diffOver = over.point.x - p.x
                let diffUnder = p.x - under.point.x
                let nearest = (diffOver < diffUnder) ? over : under
                let vLine = NSBezierPath()
                let hLine = NSBezierPath()
                
                vLine.setLineDash([4, 4], count: 2, phase: 0)
                hLine.setLineDash([6, 6], count: 2, phase: 0)
                
                vLine.move(to: CGPoint(x: p.x, y: 0))
                vLine.line(to: CGPoint(x: p.x, y: height))
                vLine.close()
                
                hLine.move(to: CGPoint(x: 0, y: p.y))
                hLine.line(to: CGPoint(x: self.frame.size.width, y: p.y))
                hLine.close()
                
                NSColor.tertiaryLabelColor.set()
                
                vLine.lineWidth = offset
                hLine.lineWidth = offset
                
                vLine.stroke()
                hLine.stroke()
                
                let dotSize: CGFloat = 4
                let path = NSBezierPath(ovalIn: CGRect(
                    x: nearest.point.x-(dotSize/2),
                    y: nearest.point.y-(dotSize/2),
                    width: dotSize,
                    height: dotSize
                ))
                NSColor.red.set()
                path.stroke()
                
                let date = self.dateFormatter.string(from: nearest.value.ts)
                let roundedValue = (nearest.value.value * 100).rounded(toPlaces: 2)
                let strValue = roundedValue >= 1 ? "\(Int(roundedValue))\(suffix)" : "\(roundedValue)\(suffix)"
                let value = toolTipFunc != nil ? toolTipFunc!(nearest.value) : strValue
                drawToolTip(self.frame, CGPoint(x: nearest.point.x+4, y: nearest.point.y+4), CGSize(width: 78, height: height), value: value, subtitle: date)
            }
        }
    }
    
    private func smoothPath(from points: [CGPoint]) -> NSBezierPath {
        let path = NSBezierPath()
        path.move(to: points[0])
        guard points.count > 2 else {
            for i in 1..<points.count { path.line(to: points[i]) }
            return path
        }
        for i in 1..<points.count {
            let p0 = points[max(i-2, 0)]
            let p1 = points[i-1]
            let p2 = points[i]
            let p3 = points[min(i+1, points.count-1)]
            let tension: CGFloat = 6.0
            let cp1 = CGPoint(x: p1.x + (p2.x - p0.x) / tension, y: p1.y + (p2.y - p0.y) / tension)
            let cp2 = CGPoint(x: p2.x - (p3.x - p1.x) / tension, y: p2.y - (p3.y - p1.y) / tension)
            path.curve(to: p2, controlPoint1: cp1, controlPoint2: cp2)
        }
        return path
    }

    public override func updateTrackingAreas() {
        self.trackingAreas.forEach({ self.removeTrackingArea($0) })
        self.addTrackingArea(NSTrackingArea(
            rect: .zero,
            options: [
                .activeAlways,
                .mouseEnteredAndExited,
                .mouseMoved,
                .inVisibleRect
            ],
            owner: self, userInfo: nil
        ))
        super.updateTrackingAreas()
    }

    public func addValue(_ value: DoubleValue) {
        self.queue.async(flags: .barrier) {
            guard !self.points.isEmpty else { return }
            self.points.remove(at: 0)
            self.points.append(value)
        }
        
        if self.window?.isVisible ?? false {
            self.display()
        }
    }
    
    public func addValue(_ value: Double) {
        self.addValue(DoubleValue(value))
    }
    
    public func reinit(_ num: Int = 60) {
        guard self.points.count != num else { return }
        
        if num < self.points.count {
            self.points = Array(self.points[self.points.count-num..<self.points.count])
        } else {
            let origin = self.points
            self.points = Array(repeating: nil, count: num)
            self.points.replaceSubrange(Range(uncheckedBounds: (lower: num-origin.count, upper: num)), with: origin)
        }
    }
    
    public func setScale(_ newScale: Scale, fixedScale: Double = 1) {
        self.scale = newScale
        self.fixedScale = fixedScale
        if self.window?.isVisible ?? false {
            self.display()
        }
    }
    
    public override func mouseEntered(with event: NSEvent) {
        guard self.isTooltipEnabled else { return }
        self.cursor = convert(event.locationInWindow, from: nil)
        self.needsDisplay = true
    }
    
    public override func mouseMoved(with event: NSEvent) {
        guard self.isTooltipEnabled else { return }
        self.cursor = convert(event.locationInWindow, from: nil)
        self.needsDisplay = true
    }
    
    public override func mouseDragged(with event: NSEvent) {
        guard self.isTooltipEnabled else { return }
        self.cursor = convert(event.locationInWindow, from: nil)
        self.needsDisplay = true
    }
    
    public override func mouseExited(with event: NSEvent) {
        guard self.isTooltipEnabled else { return }
        self.cursor = nil
        self.needsDisplay = true
    }
    
    public override func mouseDown(with: NSEvent) {
        guard self.isTooltipEnabled else { return }
        self.shadowPoints = self.points
        self.stop = true
    }
    public override func mouseUp(with: NSEvent) {
        guard self.isTooltipEnabled else { return }
        self.stop = false
    }
}

public class NetworkChartView: NSView {
    public var base: DataSizeBase = .byte
    
    private var reversedOrder: Bool
    
    private var inChart: LineChartView
    private var outChart: LineChartView
    
    public init(frame: NSRect, num: Int, minMax: Bool = true, reversedOrder: Bool = false,
                outColor: NSColor = .systemRed, inColor: NSColor = .systemBlue, scale: Scale = .none, fixedScale: Double = 1) {
        self.reversedOrder = reversedOrder
        
        let safeHeight = max(frame.height, 2)
        let topFrame = NSRect(x: frame.origin.x, y: safeHeight/2, width: frame.width, height: safeHeight/2)
        let bottomFrame = NSRect(x: frame.origin.x, y: 0, width: frame.width, height: safeHeight/2)
        let inFrame = self.reversedOrder ? topFrame : bottomFrame
        let outFrame = self.reversedOrder ? bottomFrame : topFrame
        self.inChart = LineChartView(frame: inFrame, num: num, color: inColor, scale: scale, fixedScale: fixedScale, zeroValue: 256.0)
        self.outChart = LineChartView(frame: outFrame, num: num, color: outColor, scale: scale, fixedScale: fixedScale, zeroValue: 256.0)
        
        super.init(frame: frame)
        
        self.inChart.minMax = minMax
        self.outChart.minMax = minMax
        
        self.inChart.flipY = !self.reversedOrder
        self.outChart.flipY = self.reversedOrder
        
        self.inChart.toolTipFunc = { v in
            return Units(bytes: Int64(v.value)).getReadableSpeed(base: self.base)
        }
        self.outChart.toolTipFunc = { v in
            return Units(bytes: Int64(v.value)).getReadableSpeed(base: self.base)
        }
        
        self.addSubview(self.inChart)
        self.addSubview(self.outChart)
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    public func addValue(upload: Double, download: Double) {
        self.inChart.addValue(DoubleValue(download))
        self.outChart.addValue(DoubleValue(upload))
    }
    
    public func reinit(_ num: Int = 60) {
        self.inChart.reinit(num)
        self.outChart.reinit(num)
    }
    
    public func setScale(_ newScale: Scale, _ fixedScale: Double = 1) {
        self.inChart.setScale(newScale, fixedScale: fixedScale)
        self.outChart.setScale(newScale, fixedScale: fixedScale)
    }
    
    public func setReverseOrder(_ newValue: Bool) {
        guard self.reversedOrder != newValue else { return }
        self.reversedOrder = newValue
        
        self.inChart.flipY = !self.reversedOrder
        self.outChart.flipY = self.reversedOrder
        
        let safeHeight = max(frame.height, 2)
        let topFrame = CGPoint(x: 0, y: safeHeight/2)
        let bottomFrame = CGPoint(x: 0, y: 0)
        self.inChart.setFrameOrigin(self.reversedOrder ? topFrame : bottomFrame)
        self.outChart.setFrameOrigin(self.reversedOrder ? bottomFrame : topFrame)
        
        self.inChart.display()
        self.outChart.display()
    }
    
    public func setColors(in inColor: NSColor? = nil, out outColor: NSColor? = nil) {
        if let inColor {
            self.inChart.color = inColor
        }
        if let outColor {
            self.outChart.color = outColor
        }
    }
    
    public func setTooltipState(_ newState: Bool) {
        self.inChart.isTooltipEnabled = newState
        self.outChart.isTooltipEnabled = newState
    }
    
    public override func setFrameOrigin(_ newOrigin: NSPoint) {
        super.setFrameOrigin(newOrigin)
        
        let safeHeight = max(frame.height, 2)
        let topFrame = CGPoint(x: 0, y: safeHeight/2)
        let bottomFrame = CGPoint(x: 0, y: 0)
        
        self.inChart.setFrameOrigin(self.reversedOrder ? topFrame : bottomFrame)
        self.outChart.setFrameOrigin(self.reversedOrder ? bottomFrame : topFrame)
    }
}

public class PieChartView: NSView {
    private var filled: Bool = false
    private var drawValue: Bool = false
    private var nonActiveSegmentColor: NSColor = NSColor.lightGray
    
    private var value: Double? = nil
    private var segments: [circle_segment] = []
    private var queue: DispatchQueue = DispatchQueue(label: "eu.exelban.Stats.charts.pie")
    
    public init(frame: NSRect = .zero, segments: [circle_segment] = [], filled: Bool = false, drawValue: Bool = false) {
        self.filled = filled
        self.drawValue = drawValue
        self.segments = segments
        
        super.init(frame: frame)
        
        self.setAccessibilityElement(true)
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    public override func draw(_ rect: CGRect) {
        var filled: Bool = false
        var drawValue: Bool = false
        var nonActiveSegmentColor: NSColor = NSColor.lightGray
        var value: Double? = nil
        var segments: [circle_segment] = []
        self.queue.sync {
            filled = self.filled
            drawValue = self.drawValue
            nonActiveSegmentColor = self.nonActiveSegmentColor
            value = self.value
            segments = self.segments
        }
        
        let arcWidth: CGFloat = filled ? min(self.frame.width, self.frame.height) / 2 : 10
        let fullCircle = 2 * CGFloat.pi
        let totalAmount = segments.reduce(0) { $0 + $1.value }
        let isInactive: (circle_segment) -> Bool = { $0.color == nonActiveSegmentColor.withAlphaComponent(0.5) }
        if totalAmount < 1 {
            segments.append(circle_segment(value: Double(1-totalAmount), color: nonActiveSegmentColor.withAlphaComponent(0.5)))
        }

        let centerPoint = CGPoint(x: self.frame.width/2, y: self.frame.height/2)
        let radius = (min(self.frame.width, self.frame.height) - arcWidth) / 2

        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.setShouldAntialias(true)

        context.setLineWidth(arcWidth)
        context.setLineCap(.round)

        let startAngle: CGFloat = CGFloat.pi/2
        var previousAngle = startAngle

        for segment in segments.reversed() {
            let currentAngle: CGFloat = previousAngle + (CGFloat(segment.value) * fullCircle)

            if !isInactive(segment) {
                context.saveGState()
                context.setShadow(offset: .zero, blur: 6.0, color: segment.color.withAlphaComponent(isDarkMode ? 0.5 : 0.3).cgColor)
                context.setStrokeColor(segment.color.cgColor)
                context.addArc(center: centerPoint, radius: radius, startAngle: previousAngle, endAngle: currentAngle, clockwise: false)
                context.strokePath()
                context.restoreGState()
            }

            context.setStrokeColor(segment.color.cgColor)
            context.addArc(center: centerPoint, radius: radius, startAngle: previousAngle, endAngle: currentAngle, clockwise: false)
            context.strokePath()

            previousAngle = currentAngle
        }

        if !filled {
            context.saveGState()
            context.setBlendMode(.screen)
            context.setLineWidth(2)
            context.setLineCap(.round)
            context.setStrokeColor(NSColor.white.withAlphaComponent(isDarkMode ? 0.12 : 0.2).cgColor)
            context.addArc(center: centerPoint, radius: radius + arcWidth * 0.25, startAngle: 0, endAngle: fullCircle, clockwise: false)
            context.strokePath()
            context.restoreGState()
        }
        
        if let value = value, drawValue {
            let stringAttributes = [
                NSAttributedString.Key.font: NSFont.systemFont(ofSize: 15, weight: .regular),
                NSAttributedString.Key.foregroundColor: isDarkMode ? NSColor.white : NSColor.textColor,
                NSAttributedString.Key.paragraphStyle: NSMutableParagraphStyle()
            ]
            
            let percentage = "\(Int(value.rounded(toPlaces: 2) * 100))%"
            let width: CGFloat = percentage.widthOfString(usingFont: NSFont.systemFont(ofSize: 15))
            let rect = CGRect(x: (self.frame.width-width)/2, y: (self.frame.height-11)/2, width: width, height: 12)
            let str = NSAttributedString.init(string: percentage, attributes: stringAttributes)
            str.draw(with: rect)
        }
    }
    
    public func setValue(_ value: Double) {
        self.queue.async(flags: .barrier) {
            self.value = value
        }
        if self.window?.isVisible ?? false {
            self.display()
        }
    }
    
    public func setSegments(_ segments: [circle_segment]) {
        self.queue.async(flags: .barrier) {
            self.segments = segments
        }
        if self.window?.isVisible ?? false {
            self.display()
        }
    }
    
    public func setFrame(_ frame: NSRect) {
        var original = self.frame
        original = frame
        self.frame = original
    }
    
    public func setNonActiveSegmentColor(_ newColor: NSColor) {
        guard self.nonActiveSegmentColor != newColor else { return }
        self.queue.async(flags: .barrier) {
            self.nonActiveSegmentColor = newColor
        }
        if self.window?.isVisible ?? false {
            self.display()
        }
    }
}

public class HalfCircleGraphView: NSView {
    public var id: String = UUID().uuidString
    
    private var value: Double = 0.0
    private var text: String? = nil
    private var queue: DispatchQueue = DispatchQueue(label: "eu.exelban.Stats.charts.halfcircle")
    
    public var color: NSColor = NSColor.systemBlue
    
    public override init(frame: NSRect) {
        super.init(frame: frame)
        self.setAccessibilityElement(true)
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    public override func draw(_ rect: CGRect) {
        var value: Double = 0.0
        var text: String? = nil
        var color: NSColor = NSColor.systemBlue
        self.queue.sync {
            value = self.value
            text = self.text
            color = self.color
        }
        
        let arcWidth: CGFloat = 10.0
        let radius = (min(self.frame.width, self.frame.height) - arcWidth) / 2
        let centerPoint = CGPoint(x: self.frame.width/2, y: self.frame.height/2)

        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.setShouldAntialias(true)

        context.setLineWidth(arcWidth)
        context.setLineCap(.round)

        var segments: [circle_segment] = [
            circle_segment(value: value, color: color)
        ]
        if value < 1 {
            segments.append(circle_segment(value: Double(1-value), color: NSColor.lightGray.withAlphaComponent(0.5)))
        }

        let startAngle: CGFloat = -(1/4)*CGFloat.pi
        let endCircle: CGFloat = (7/4)*CGFloat.pi - (1/4)*CGFloat.pi
        var previousAngle = startAngle

        context.saveGState()
        context.translateBy(x: self.frame.width, y: 0)
        context.scaleBy(x: -1, y: 1)

        for (i, segment) in segments.enumerated() {
            let currentAngle: CGFloat = previousAngle + (CGFloat(segment.value) * endCircle)

            if i == 0 && value > 0 {
                context.saveGState()
                context.setShadow(offset: .zero, blur: 6.0, color: segment.color.withAlphaComponent(isDarkMode ? 0.5 : 0.3).cgColor)
                context.setStrokeColor(segment.color.cgColor)
                context.addArc(center: centerPoint, radius: radius, startAngle: previousAngle, endAngle: currentAngle, clockwise: false)
                context.strokePath()
                context.restoreGState()
            }

            context.setStrokeColor(segment.color.cgColor)
            context.addArc(center: centerPoint, radius: radius, startAngle: previousAngle, endAngle: currentAngle, clockwise: false)
            context.strokePath()

            previousAngle = currentAngle
        }

        context.restoreGState()
        
        if let text = text {
            let style = NSMutableParagraphStyle()
            style.alignment = .center
            let stringAttributes = [
                NSAttributedString.Key.font: NSFont.systemFont(ofSize: 10, weight: .regular),
                NSAttributedString.Key.foregroundColor: isDarkMode ? NSColor.white : NSColor.textColor,
                NSAttributedString.Key.paragraphStyle: style
            ]
            
            let width: CGFloat = text.widthOfString(usingFont: NSFont.systemFont(ofSize: 10))
            let rect = CGRect(x: ((self.frame.width-width)/2)-0.5, y: (self.frame.height-6)/2, width: width, height: 13)
            let str = NSAttributedString.init(string: text, attributes: stringAttributes)
            str.draw(with: rect)
        }
    }
    
    public func setValue(_ value: Double) {
        self.queue.async(flags: .barrier) {
            self.value = value > 1 ? value/100 : value
        }
        if self.window?.isVisible ?? false {
            self.display()
        }
    }
    
    public func setText(_ value: String) {
        self.queue.async(flags: .barrier) {
            self.text = value
        }
        if self.window?.isVisible ?? false {
            self.display()
        }
    }
}

internal class TachometerGraphView: NSView {
    private var filled: Bool
    private var segments: [circle_segment]
    private var queue: DispatchQueue = DispatchQueue(label: "eu.exelban.Stats.charts.tachometer")
    
    internal init(frame: NSRect, segments: [circle_segment], filled: Bool = true) {
        self.filled = filled
        self.segments = segments
        
        super.init(frame: frame)
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    public override func draw(_ rect: CGRect) {
        var filled: Bool = false
        var segments: [circle_segment] = []
        self.queue.sync {
            filled = self.filled
            segments = self.segments
        }
        
        let arcWidth: CGFloat = filled ? min(self.frame.width, self.frame.height) / 2 : 10
        let totalAmount = segments.reduce(0) { $0 + $1.value }
        let inactiveColor = NSColor.lightGray.withAlphaComponent(0.5)
        if totalAmount < 1 {
            segments.append(circle_segment(value: Double(1-totalAmount), color: inactiveColor))
        }

        let centerPoint = CGPoint(x: self.frame.width/2, y: self.frame.height/2)
        let radius = (min(self.frame.width, self.frame.height) - arcWidth) / 2

        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.setShouldAntialias(true)
        context.setLineWidth(arcWidth)
        context.setLineCap(.butt)

        context.translateBy(x: self.frame.width, y: -4)
        context.scaleBy(x: -1, y: 1)

        let startAngle: CGFloat = 0
        let endCircle: CGFloat = CGFloat.pi
        var previousAngle = startAngle

        for segment in segments {
            let currentAngle: CGFloat = previousAngle + (CGFloat(segment.value) * endCircle)

            if segment.color != inactiveColor {
                context.saveGState()
                context.setShadow(offset: .zero, blur: 6.0, color: segment.color.withAlphaComponent(isDarkMode ? 0.5 : 0.3).cgColor)
                context.setStrokeColor(segment.color.cgColor)
                context.addArc(center: centerPoint, radius: radius, startAngle: previousAngle, endAngle: currentAngle, clockwise: false)
                context.strokePath()
                context.restoreGState()
            }

            context.setStrokeColor(segment.color.cgColor)
            context.addArc(center: centerPoint, radius: radius, startAngle: previousAngle, endAngle: currentAngle, clockwise: false)
            context.strokePath()

            previousAngle = currentAngle
        }
    }
    
    internal func setSegments(_ segments: [circle_segment]) {
        self.queue.async(flags: .barrier) {
            self.segments = segments
        }
        if self.window?.isVisible ?? false {
            self.display()
        }
    }
    
    internal func setFrame(_ frame: NSRect) {
        var original = self.frame
        original = frame
        self.frame = original
    }
}

public class ColumnChartView: NSView {
    private var values: [ColorValue] = []
    private var cursor: CGPoint? = nil
    private var queue: DispatchQueue = DispatchQueue(label: "eu.exelban.Stats.charts.column")
    
    public init(frame: NSRect = NSRect.zero, num: Int) {
        super.init(frame: frame)
        self.values = Array(repeating: ColorValue(0, color: .controlAccentColor), count: num)
        
        self.addTrackingArea(NSTrackingArea(
            rect: CGRect(x: 0, y: 0, width: self.frame.width, height: self.frame.height),
            options: [
                .activeAlways,
                .mouseEnteredAndExited,
                .mouseMoved,
                .inVisibleRect
            ],
            owner: self, userInfo: nil
        ))
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    public override func draw(_ dirtyRect: NSRect) {
        var values: [ColorValue] = []
        self.queue.sync {
            values = self.values
        }
        
        guard !values.isEmpty else { return }
        
        let blocks: Int = 16
        let spacing: CGFloat = 2
        let count: CGFloat = CGFloat(values.count)
        guard count > 0, self.frame.width > 0, self.frame.height > 0 else { return }
        
        let partitionSize: CGSize = CGSize(width: (self.frame.width - (count*spacing)) / count, height: self.frame.height)
        let blockSize = CGSize(width: partitionSize.width-(spacing*2), height: ((partitionSize.height - spacing - 1)/CGFloat(blocks))-1)
        
        var list: [(value: Double, path: NSBezierPath)] = []
        var x: CGFloat = 0
        for i in 0..<values.count {
            let partition = NSBezierPath(
                roundedRect: NSRect(x: x, y: 0, width: partitionSize.width, height: partitionSize.height),
                xRadius: 3, yRadius: 3
            )
            NSColor.underPageBackgroundColor.withAlphaComponent(0.5).setFill()
            partition.fill()
            partition.close()
            
            let value = values[i]
            let color = value.color ?? .controlAccentColor
            let activeBlockNum = Int(round(value.value*Double(blocks)))
            let h = value.value*(partitionSize.height-spacing)
            
            if dirtyRect.height < 30 && h != 0 {
                let barRect = NSRect(x: x+spacing, y: 1, width: partitionSize.width-(spacing*2), height: h)
                let cornerRadius: CGFloat = 3
                let block = NSBezierPath()
                block.move(to: CGPoint(x: barRect.minX, y: barRect.minY))
                block.line(to: CGPoint(x: barRect.minX, y: barRect.maxY - cornerRadius))
                block.curve(to: CGPoint(x: barRect.minX + cornerRadius, y: barRect.maxY),
                           controlPoint1: CGPoint(x: barRect.minX, y: barRect.maxY),
                           controlPoint2: CGPoint(x: barRect.minX, y: barRect.maxY))
                block.line(to: CGPoint(x: barRect.maxX - cornerRadius, y: barRect.maxY))
                block.curve(to: CGPoint(x: barRect.maxX, y: barRect.maxY - cornerRadius),
                           controlPoint1: CGPoint(x: barRect.maxX, y: barRect.maxY),
                           controlPoint2: CGPoint(x: barRect.maxX, y: barRect.maxY))
                block.line(to: CGPoint(x: barRect.maxX, y: barRect.minY))
                block.close()
                let barGradient = NSGradient(starting: color.withAlphaComponent(0.7), ending: color)
                barGradient?.draw(in: block, angle: 90)
            } else {
                guard let context = NSGraphicsContext.current?.cgContext else { break }
                var y: CGFloat = spacing
                for b in 0..<blocks {
                    let block = NSBezierPath(
                        roundedRect: NSRect(x: x+spacing, y: y, width: blockSize.width, height: blockSize.height),
                        xRadius: 1, yRadius: 1
                    )
                    let isActive = activeBlockNum > b
                    if isActive {
                        context.saveGState()
                        context.setShadow(offset: .zero, blur: 2.0, color: color.withAlphaComponent(isDarkMode ? 0.3 : 0.15).cgColor)
                        color.setFill()
                        block.fill()
                        context.restoreGState()
                    } else {
                        NSColor.controlBackgroundColor.withAlphaComponent(0.4).setFill()
                        block.fill()
                    }
                    block.close()
                    y += blockSize.height + 1
                }
            }
            
            x += partitionSize.width + spacing
            list.append((value: value.value, path: partition))
        }
        
        if let p = self.cursor {
            let matchingBlock = list.first(where: { $0.path.contains(p) })
            if let block = matchingBlock {
                let value = "\(Int(block.value.rounded(toPlaces: 2) * 100))%"
                let width: CGFloat = block.value == 1 ? 38 : block.value > 0.1 ? 32 : 24
                let tooltipX = min(p.x+4, self.frame.width - width)
                let tooltipY = min(p.y+4, self.frame.height - partitionSize.height)
                drawToolTip(self.frame, CGPoint(x: tooltipX, y: tooltipY), CGSize(width: width, height: min(partitionSize.height, self.frame.height)), value: value)
            }
        }
    }
    
    public func setValues(_ values: [ColorValue]) {
        self.queue.async(flags: .barrier) {
            self.values = values
        }
        if self.window?.isVisible ?? false {
            self.display()
        }
    }
    
    public override func mouseEntered(with event: NSEvent) {
        self.cursor = convert(event.locationInWindow, from: nil)
        self.display()
    }
    public override func mouseMoved(with event: NSEvent) {
        self.cursor = convert(event.locationInWindow, from: nil)
        self.display()
    }
    public override func mouseDragged(with event: NSEvent) {
        self.cursor = convert(event.locationInWindow, from: nil)
        self.display()
    }
    public override func mouseExited(with event: NSEvent) {
        self.cursor = nil
        self.display()
    }
    
    public override func updateTrackingAreas() {
        self.trackingAreas.forEach({ self.removeTrackingArea($0) })
        self.addTrackingArea(NSTrackingArea(
            rect: .zero,
            options: [
                .activeAlways,
                .mouseEnteredAndExited,
                .mouseMoved,
                .inVisibleRect
            ],
            owner: self, userInfo: nil
        ))
        super.updateTrackingAreas()
    }
}

public class ActivityRingsView: NSView {
    public struct Ring {
        public let value: Double
        public let color: NSColor

        public init(value: Double, color: NSColor) {
            self.value = min(max(value, 0), 1)
            self.color = color
        }
    }

    private var rings: [Ring] = []
    private var queue: DispatchQueue = DispatchQueue(label: "eu.exelban.Stats.charts.activityrings")

    public override init(frame: NSRect) {
        super.init(frame: frame)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public override func draw(_ rect: CGRect) {
        var rings: [Ring] = []
        self.queue.sync {
            rings = self.rings
        }
        guard !rings.isEmpty, let context = NSGraphicsContext.current?.cgContext else { return }
        context.setShouldAntialias(true)

        let center = CGPoint(x: bounds.midX, y: bounds.midY)
        let ringWidth: CGFloat = 6
        let gap: CGFloat = 3
        let maxRadius = min(bounds.width, bounds.height) / 2 - 2
        let startAngle: CGFloat = .pi / 2

        for (i, ring) in rings.enumerated() {
            let radius = maxRadius - CGFloat(i) * (ringWidth + gap)
            guard radius > 0 else { continue }

            // Track
            context.setLineWidth(ringWidth)
            context.setLineCap(.round)
            context.setStrokeColor(ring.color.withAlphaComponent(isDarkMode ? 0.15 : 0.12).cgColor)
            context.addArc(center: center, radius: radius, startAngle: 0, endAngle: 2 * .pi, clockwise: false)
            context.strokePath()

            guard ring.value > 0.005 else { continue }

            let endAngle = startAngle - CGFloat(ring.value) * 2 * .pi

            // Glow pass
            context.saveGState()
            context.setShadow(offset: .zero, blur: 6.0, color: ring.color.withAlphaComponent(isDarkMode ? 0.6 : 0.35).cgColor)
            context.setLineWidth(ringWidth)
            context.setLineCap(.round)
            context.setStrokeColor(ring.color.cgColor)
            context.addArc(center: center, radius: radius, startAngle: startAngle, endAngle: endAngle, clockwise: true)
            context.strokePath()
            context.restoreGState()

            // Crisp arc
            context.setLineWidth(ringWidth)
            context.setLineCap(.round)
            context.setStrokeColor(ring.color.cgColor)
            context.addArc(center: center, radius: radius, startAngle: startAngle, endAngle: endAngle, clockwise: true)
            context.strokePath()

            // Leading-edge bright dot
            let dotRadius: CGFloat = ringWidth / 2
            let dotCenter = CGPoint(
                x: center.x + radius * cos(endAngle),
                y: center.y + radius * sin(endAngle)
            )
            context.saveGState()
            context.setShadow(offset: .zero, blur: 4.0, color: ring.color.withAlphaComponent(0.7).cgColor)
            let brighter = ring.color.blended(withFraction: 0.3, of: .white) ?? ring.color
            context.setFillColor(brighter.cgColor)
            context.fillEllipse(in: CGRect(
                x: dotCenter.x - dotRadius,
                y: dotCenter.y - dotRadius,
                width: dotRadius * 2,
                height: dotRadius * 2
            ))
            context.restoreGState()
        }
    }

    public func setRings(_ rings: [Ring]) {
        self.queue.async(flags: .barrier) {
            self.rings = rings
        }
        if self.window?.isVisible ?? false {
            self.display()
        }
    }
}

public class StackedBarChartView: NSView {
    private var segments: [circle_segment] = []
    private var queue: DispatchQueue = DispatchQueue(label: "eu.exelban.Stats.charts.stackedbar")

    public override init(frame: NSRect) {
        super.init(frame: frame)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public override func draw(_ rect: CGRect) {
        var segments: [circle_segment] = []
        self.queue.sync {
            segments = self.segments
        }

        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.setShouldAntialias(true)

        let barRect = self.bounds
        let cornerRadius = barRect.height / 2

        let trackPath = NSBezierPath(roundedRect: barRect, xRadius: cornerRadius, yRadius: cornerRadius)
        (isDarkMode ? NSColor.white.withAlphaComponent(0.08) : NSColor.black.withAlphaComponent(0.06)).setFill()
        trackPath.fill()

        let totalValue = segments.reduce(0.0) { $0 + $1.value }
        guard totalValue > 0 else { return }

        context.saveGState()
        trackPath.addClip()

        var x: CGFloat = 0
        for segment in segments {
            let segWidth = barRect.width * CGFloat(segment.value / totalValue)
            guard segWidth > 0.5 else { continue }
            let segRect = NSRect(x: x, y: 0, width: segWidth, height: barRect.height)

            context.saveGState()
            context.setShadow(offset: .zero, blur: 4.0, color: segment.color.withAlphaComponent(isDarkMode ? 0.5 : 0.25).cgColor)
            segment.color.setFill()
            NSBezierPath(rect: segRect).fill()
            context.restoreGState()

            let lighter = segment.color.blended(withFraction: 0.15, of: .white) ?? segment.color
            let gradient = NSGradient(colorsAndLocations:
                (segment.color.withAlphaComponent(0.75), 0.0),
                (segment.color, 0.5),
                (lighter, 1.0)
            )
            gradient?.draw(in: segRect, angle: 90)

            x += segWidth
        }

        let highlightRect = NSRect(x: 0, y: barRect.height * 0.5, width: barRect.width, height: barRect.height * 0.5)
        let highlightGradient = NSGradient(colorsAndLocations:
            (NSColor.white.withAlphaComponent(0.0), 0.0),
            (NSColor.white.withAlphaComponent(isDarkMode ? 0.1 : 0.2), 1.0)
        )
        highlightGradient?.draw(in: highlightRect, angle: 90)

        context.restoreGState()
    }

    public func setSegments(_ segments: [circle_segment]) {
        self.queue.async(flags: .barrier) {
            self.segments = segments
        }
        if self.window?.isVisible ?? false {
            self.display()
        }
    }
}

public class GridChartView: NSView {
    private let okColor: NSColor = .systemGreen
    private let notOkColor: NSColor = .systemRed
    private let inactiveColor: NSColor = .underPageBackgroundColor.withAlphaComponent(0.4)
    
    private var values: [NSColor] = []
    private let grid: (rows: Int, columns: Int)
    private var queue: DispatchQueue = DispatchQueue(label: "eu.exelban.Stats.charts.grid")
    
    public init(frame: NSRect, grid: (rows: Int, columns: Int)) {
        self.grid = grid
        super.init(frame: frame)
        let totalCells = max(grid.rows * grid.columns, 1)
        self.values = Array(repeating: self.inactiveColor, count: totalCells)
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    public override func draw(_ dirtyRect: NSRect) {
        var grid: (rows: Int, columns: Int) = (0, 0)
        var values: [NSColor] = []
        self.queue.sync {
            grid = self.grid
            values = self.values
        }
        
        let spacing: CGFloat = 2
        let size: CGSize = CGSize(
            width: (self.frame.width - ((CGFloat(grid.rows)-1) * spacing)) / CGFloat(grid.rows),
            height: (self.frame.height - ((CGFloat(grid.columns)-1) * spacing)) / CGFloat(grid.columns)
        )
        var origin: CGPoint = CGPoint(x: 0, y: (size.height + spacing) * CGFloat(grid.columns - 1))
        
        var i: Int = 0
        for _ in 0..<grid.columns {
            for _ in 0..<grid.rows {
                let box = NSBezierPath(roundedRect: NSRect(origin: origin, size: size), xRadius: 1, yRadius: 1)
                values[i].setFill()
                box.fill()
                box.close()
                i += 1
                origin.x += size.width + spacing
            }
            origin.x = 0
            origin.y -= size.height + spacing
        }
    }
    
    public func addValue(_ value: Bool) {
        self.queue.async(flags: .barrier) {
            self.values.remove(at: 0)
            self.values.append(value ? self.okColor : self.notOkColor)
        }
        
        if self.window?.isVisible ?? false {
            self.display()
        }
    }
}
