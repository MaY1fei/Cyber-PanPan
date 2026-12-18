import Cocoa
import AVFoundation

func drawDisc(_ scale:CGFloat, _ color:NSColor) {
    NSGraphicsContext.saveGraphicsState()
    var tr = AffineTransform()
    tr.scale(scale)
    (tr as NSAffineTransform).concat()
    color.setStroke();color.setFill()
    func path(_ p:NSBezierPath, _ width:Double=3.6){
        p.lineWidth = scale < 1 ? 4.7 : width; p.lineCapStyle = .round;p.lineJoinStyle = .round;p.stroke()
    }
    let top = NSBezierPath(ovalIn:NSRect(x:24,y:39,width:52,height:28))
    path(top)
    let base=NSBezierPath()
    base.move(to:NSPoint(x:24,y:53));base.line(to:NSPoint(x:24,y:44))
    base.curve(to:NSPoint(x:76,y:44),controlPoint1:NSPoint(x:24,y:25.3),controlPoint2:NSPoint(x:76,y:25.3))
    base.line(to:NSPoint(x:76,y:53));path(base)
    NSBezierPath(ovalIn:NSRect(x:44,y:49.5,width:12,height:7)).fill()
    let p=NSBezierPath()
    p.move(to:NSPoint(x:31,y:70));p.curve(to:NSPoint(x:61,y:72.6),controlPoint1:NSPoint(x:39,y:74.1),controlPoint2:NSPoint(x:51,y:74.8));path(p)
    let q=NSBezierPath()
    q.move(to:NSPoint(x:69,y:27));q.curve(to:NSPoint(x:39,y:24.4),controlPoint1:NSPoint(x:61,y:22.9),controlPoint2:NSPoint(x:49,y:22.2));path(q)
    NSGraphicsContext.restoreGraphicsState()
}

let prefs = UserDefaults.standard
func asset(_ name:String,_ ext:String)->URL {
    Bundle.main.url(forResource:name,withExtension:ext)!
}
enum Placement {
    static let key = "lastToyFrame"
    static func remember(_ window:NSWindow) {
        let frame = window.frame
        guard NSScreen.screens.contains(where: { $0.frame.intersects(frame) }) else { return }
        prefs.set(NSStringFromRect(frame),forKey:key)
    }
    static func restore(size:CGFloat, screens:[NSRect], primary:NSRect, panel:NSSize? = nil) -> NSRect {
        let dimensions = panel ?? NSSize(width:size,height:size)
        let fallback = NSRect(x:primary.maxX-size-26,y:primary.minY+12,width:size,height:size)
        guard let stored = prefs.string(forKey:key) else {return fallback}
        let previous = NSRectFromString(stored)
        let center = NSPoint(x:previous.midX,y:previous.midY)
        guard previous.width > 0, previous.height > 0,
              let screen = screens.first(where:{$0.contains(center)}) else {return fallback}
        let x = min(max(center.x-dimensions.width/2,screen.minX),screen.maxX-dimensions.width)
        let y = min(max(center.y-dimensions.height/2,screen.minY),screen.maxY-dimensions.height)
        return NSRect(origin:NSPoint(x:x,y:y),size:dimensions)
    }
}
// The 25 ms ratchet samples never overlap (66 ms minimum interval).
// Share a single audio graph for each burst of clicks.
final class RatchetOutput {
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let pitch = AVAudioUnitVarispeed()
    private var buffers:[AVAudioPCMBuffer] = []
    private var sleepTimer:Timer?
    init(_ prefix:String = "ratchet", count:Int = 7) {
        for i in 0..<count {
            guard let file = try? AVAudioFile(forReading:asset(prefix+String(i),"wav")),
                  let buffer = AVAudioPCMBuffer(pcmFormat:file.processingFormat,frameCapacity:AVAudioFrameCount(file.length)),
                  (try? file.read(into:buffer)) != nil else {return}
            buffers.append(buffer)
        }
        engine.attach(player)
        engine.attach(pitch)
        engine.connect(player,to:pitch,format:buffers[0].format)
        engine.connect(pitch,to:engine.mainMixerNode,format:buffers[0].format)
    }
    func play(_ index:Int, volume:Float, rate:Float)->Bool {
        guard buffers.indices.contains(index), player.engine != nil else {return false}
        if !engine.isRunning {
            do {try engine.start()} catch {return false}
        }
        if pitch.rate != rate {pitch.rate = rate}
        player.volume = volume
        player.scheduleBuffer(buffers[index],at:nil,options:.interrupts)
        if !player.isPlaying {player.play()}
        let end = Date(timeIntervalSinceNow:0.24)
        if let timer=sleepTimer {
            timer.fireDate=end
        } else {
            let timer=Timer(fire:end,interval:0,repeats:false){[weak self] _ in self?.stop()}
            sleepTimer=timer
            RunLoop.main.add(timer,forMode:.common)
        }
        return true
    }
    func stop(){
        sleepTimer?.invalidate();sleepTimer = nil
        if player.isPlaying {player.stop()}
        if engine.isRunning {engine.pause()}
    }
}
final class Toy: NSView {
    var kind = prefs.integer(forKey:"toy")
    var level = min(100,max(0,prefs.object(forKey:"toyVolume") as? Int ?? 50))
    var gain:Float { muted ? 0 : Float(level)/50 }
    var metalGain:Float { gain <= 1 ? gain : 1 + (gain-1)*0.20 }
    private weak var levelLabel:NSTextField?
    private weak var muteItem:NSMenuItem?
    var inertia = min(10,max(1,prefs.object(forKey:"spinDuration") as? Int ?? 4))
    private weak var inertiaLabel:NSTextField?
    @objc func adjustInertia(_ sender:NSSlider) {
        inertia = Int(sender.doubleValue.rounded())
        sender.integerValue = inertia
        inertiaLabel?.stringValue = "\(inertia) 秒"
        prefs.set(inertia,forKey:"spinDuration")
    }
    private func addSlider(to menu:NSMenu, spin:Bool = false) {
        let row = NSMenuItem()
        let panel = NSView(frame:NSRect(x:0,y:0,width:238,height:44))
        let name = NSTextField(labelWithString:spin ? "惯性" : "音量")
        name.frame = NSRect(x:20,y:13,width:36,height:18)
        let value = NSTextField(labelWithString:spin ? "\(inertia) 秒" : "\(level)%")
        value.font = .monospacedDigitSystemFont(ofSize:12,weight:.medium)
        value.alignment = .right
        value.frame = NSRect(x:176,y:13,width:46,height:17)
        let slider = NSSlider(value:Double(spin ? inertia : level),minValue:spin ? 1 : 0,maxValue:spin ? 10 : 100,target:self,action:spin ? #selector(adjustInertia(_:)) : #selector(adjustVolume(_:)))
        slider.frame = NSRect(x:58,y:10,width:118,height:24)
        slider.isContinuous = true
        slider.setAccessibilityLabel(spin ? "拨轮惯性秒数" : "赛博盘盘音量")
        panel.addSubview(name);panel.addSubview(slider);panel.addSubview(value)
        if spin {inertiaLabel = value} else {levelLabel = value}
        row.view = panel
        menu.addItem(row)
    }
    @objc func adjustVolume(_ sender:NSSlider) {
        let oldGain = gain, oldMetal = metalGain
        level = Int(sender.doubleValue.rounded())
        prefs.set(level,forKey:"toyVolume")
        levelLabel?.stringValue = "\(level)%"
        if muted && level > 0 {
            muted = false
            prefs.set(false,forKey:"mute")
            muteItem?.state = .off
        }
        if gain == 0 {ratchet?.stop(); trackSound?.stop()}
        for player in sounds.flatMap({$0}) + lift + [rub].compactMap({$0}) where player.isPlaying {
            if gain == 0 {player.stop()}
            else if oldGain > 0 {player.volume = min(1,player.volume * (player === rub ? gain / oldGain : metalGain / oldMetal))}
        }
    }
    var muted = prefs.bool(forKey:"mute")
    var polish = 0.0
    var last = CGPoint.zero
    var rollerPhase = 0.0
    var rollerSpeed = 0.0
    private var rollerTime = 0.0
    private var lastStroke = 0.0
    private func runRoller(){
        let t = now
        let elapsed = min(0.05,max(0,t-rollerTime))
        rollerTime = t
        if held && t-lastStroke > 0.055 {rollerSpeed = 0}
        if !held && t>rubUntil {rollerSpeed *= exp(-elapsed*9.5)}
        if abs(rollerSpeed)<0.20 {rollerSpeed = 0}
        let distance = rollerSpeed*elapsed
        rollerPhase = (rollerPhase+distance).truncatingRemainder(dividingBy:1)
        polish = min(1,polish+abs(distance)*0.00038)
        let level = gain * Float(0.29*min(1,abs(rollerSpeed)/11))
        if level>0 {
            if rub?.volume != level {rub?.volume = level}
            if rub?.isPlaying == false {rub?.play()}
        } else {rub?.stop()}
    }
    private func pushRoller(_ velocity:Double) {
        if tick == nil {rollerTime = now}
        rollerSpeed = max(-18,min(18,velocity))
        animate()
    }

    var tick: Timer?
    var lastMove = 0.0
    var moving = false
    var dragAnchor = NSPoint.zero
    let rub = try? AVAudioPlayer(contentsOf:asset("rub","wav"))

    var images:[CGImage] = []
    var angle = 0.0, speed = 0.0, position = -1.0, target = -1.0
    var held = false
    let lift = (0..<3).compactMap { try? AVAudioPlayer(contentsOf:asset("lift"+String($0),"wav")) }
    var pair = 0
    var clicked = 0.0
    let sounds = ["ratchet","snap"].map { name in
        (0..<(name == "snap" ? 6 : 7)).compactMap { try? AVAudioPlayer(contentsOf:asset(name+String($0),"wav")) }
    }
    private var ratchet:RatchetOutput?
    var index = 0
    var slideStart = 0.0, origin = 0.0, grip = 0.0
    var sliding = false, landed = false, locked = false
    var now:Double {ProcessInfo.processInfo.systemUptime}
    func detent(beadVelocity:Double = 0, landing:Bool = false){
        guard gain > 0, kind == 1 || kind == 2 else {return}
        if kind == 1 && now-clicked < (landing ? 0.035 : 0.066) {return}
        let bank = sounds[kind-1]
        guard !bank.isEmpty else {return}
        let intensity = min(1,abs(beadVelocity)/(0.80*wheelLimit*60))
        clicked = now
        let slot = kind == 2 ? (pair*2 + (target < 0 ? 1 : 0)) : (intensity > 0.55 ? 4+index%3 : index%4)
        let player = bank[slot]
        index += 1
        let volume = metalGain * (kind == 2 ? 0.83 : (landing ? 0.36 : Float(0.52 + intensity*0.26)))
        if kind == 1 {
            let rate = Float(0.92+intensity*0.21)
            if ratchet?.play(slot,volume:volume,rate:rate) == true {return}
            player.rate = rate
        }
        player.volume = volume
        player.currentTime = 0
        player.play()
    }
    func snapTo(_ end:Double){
        target = end
        origin = position
        pair = (pair+Int.random(in:1...2))%3
        if gain > 0 && end < 0 && lift.count == 3 {
            let motion = lift[pair]
            motion.volume = 0.83 * metalGain
            motion.currentTime = 0
            motion.play()
        }
        slideStart = now
        sliding = true
        landed = false
        locked = true
        animate()
    }
    func updateSlider(){
        guard sliding else {return}
        let t = (now-slideStart)/0.050
        if t < 1 {
            position = origin+(target-origin)*t*t
        } else {
            if !landed { landed = true; detent() }
            let rebound = min(1,(t-1)*1.25)
            position = target*(1-0.044*sin(.pi*rebound)*(1-rebound))
            if rebound >= 1 {position = target; sliding = false}
        }
    }
    var beadAngle = Double.pi * 3/8
    var beadSpeed = 0.0
    var rolling = false
    // Radius and radial speed in units of panel width.
    let innerRadius = 0.244, outerRadius = 0.294
    var beadRadius = 0.244, radialVelocity = 0.0
    private var beadTime = 0.0
    private var previousAngle = 0.0
    private let slot = Double.pi/8

    private var seat: Double?
    private var coastDirection = 0.0
    private var pendingLanding = false
    private func parkBead() {
        seat = nil
        pendingLanding = false
        coastDirection = 0
        beadAngle = angle + ((beadAngle-angle)/slot).rounded()*slot
        beadSpeed = 0
        beadRadius = innerRadius; radialVelocity = 0
        rolling = false
    }
    private func advanceBead(){
        let t = now
        let dt = min(0.075,max(0.001,t-beadTime))
        beadTime = t
        let oldBall = beadAngle
        let oldPhase = (oldBall-previousAngle)/slot
        let delta = angle-previousAngle
        previousAngle = angle
        let drive = max(-30,min(30,delta/dt))
        if abs(drive)>0.08 || (!held && speed != 0) {
            seat = nil
            pendingLanding = false
        }
        if seat == nil && abs(drive)<=0.08 && (held || speed == 0) && abs(beadSpeed)<=1.45 {
            // Keep the same pocket through overshoot, even at a slot boundary.
            let center = angle + ((beadAngle-angle)/slot).rounded()*slot
            seat = center
            pendingLanding = coastDirection != 0
            if coastDirection != 0 {
                let distance = center-beadAngle
                let direction = abs(distance)>0.07 ? (distance>0 ? 1.0 : -1.0) : coastDirection
                beadSpeed = direction * max(0.9,3.65-13*abs(distance))
            }
        }
        let steps = Int(ceil(dt*180))
        let h = dt/Double(steps)
        for _ in 0..<steps {
            let offset: Double
            if let center = seat {
                let error = center-beadAngle
                beadSpeed += (365*error-8.6*beadSpeed)*h
                beadAngle += beadSpeed*h
                // A ball climbs the pocket wall on either side and sinks as it settles.
                offset = min(0.025, 0.82*error*error + 0.00065*beadSpeed*beadSpeed)
            } else {
                let response = abs(drive)>abs(beadSpeed) && drive*beadSpeed>=0 ? 5.0 : 1.85
                beadSpeed += (0.80*drive-beadSpeed)*(1-exp(-response*h))
                beadAngle += beadSpeed*h
                if abs(beadSpeed)>1 {coastDirection = beadSpeed>0 ? 1 : -1}
                let force = min(1.3,beadSpeed*beadSpeed/53)
                offset = max(coastDirection == 0 ? 0 : 0.019,(outerRadius-innerRadius)*force)
            }
            radialVelocity += (195*(innerRadius+offset-beadRadius)-22*radialVelocity)*h
            beadRadius += radialVelocity*h
            if beadRadius >= outerRadius {
                beadRadius = outerRadius
                radialVelocity = 0
            } else if beadRadius <= innerRadius {
                beadRadius = innerRadius
                radialVelocity = 0
            }
        }
        rolling = seat == nil || beadRadius-innerRadius>0.0002 || abs(radialVelocity)>0.003 || abs(beadSpeed)>0.045 || abs((seat ?? beadAngle)-beadAngle)>0.003
        // Compare unwrapped angles so reversing and crossing 2π need no special cases.
        if let center = seat {
            if pendingLanding && (oldBall-center)*(beadAngle-center) <= 0 {
                pendingLanding = false
                detent(beadVelocity:beadSpeed,landing:true)
            }
        } else if abs(beadSpeed) > 0.08 {
            let phase = (beadAngle-angle)/slot
            let crossed = phase > oldPhase ? floor(phase) > floor(oldPhase) : ceil(phase) < ceil(oldPhase)
            if crossed {detent(beadVelocity:beadSpeed)}
        }
        if !rolling {parkBead()}
    }
    func turn(_ amount:Double){
        angle += amount
    }
    // The two plates slide on a common axis. Positions are measured in detents.
    private let stroke = 10.0
    private let tilt = Double.pi / 30
    private var choc = 0.0, goal = 0.0, start = 0.0
    private var motionTime = 0.0, duration = 0.0, lastHit = 0.0
    private var notch = 0, sample = 0
    private var dragged = false
    private var trackSound: RatchetOutput?

    private func moveTrack(_ value:Double) {
        choc = min(stroke,max(-stroke,value))
        // Small dead band prevents repeated clicks with a stationary finger.
        guard abs(choc-Double(notch)) >= 0.60 else {return}
        let next = Int(choc.rounded())
        let up = next > notch
        notch = next
        let end = abs(next) == Int(stroke)
        let t = now
        guard gain > 0, end || t-lastHit >= 0.022 else {return}
        let fast = t-lastHit < 0.044
        lastHit = t
        sample = (sample+1)%6
        let key = end ? (up ? 12 : 13) : (up ? 0 : 6)+sample
        _ = trackSound?.play(key,volume:metalGain*(end ? 0.83 : fast ? 0.54 : 0.65),rate:1)
    }
    private var wheelDrive = false
    private let secondsPerWheelSlot = 0.024

    private func pushTrack(_ direction:Double) {
        let continuing = sliding && wheelDrive && (goal-choc)*direction > 0
        let base = continuing ? goal : choc.rounded()
        let next = min(stroke,max(-stroke,base+4*direction))
        if continuing {
            // Extend the travel without restarting the clock on each wheel event.
            goal = next
            return
        }
        goal = next
        start = choc
        sliding = goal != start
        wheelDrive = sliding
        if sliding {
            motionTime = now
            animate()
        }
    }
    private func glide(to value:Double) {
        wheelDrive = false
        let limit = min(stroke,max(-stroke,value.rounded()))
        guard limit != goal || (!sliding && choc != limit) else {return}
        start = choc
        goal = limit
        sliding = start != goal
        guard sliding else {return}
        duration = max(0.055,abs(goal-start)*0.038)
        motionTime = now
        animate()
    }
    private func advanceTrack() {
        guard sliding else {return}
        if wheelDrive {
            let distance = (now-motionTime)/secondsPerWheelSlot
            let remaining = goal-start
            if distance >= abs(remaining) {
                moveTrack(goal)
                sliding = false
                wheelDrive = false
            } else {
                moveTrack(start + (remaining > 0 ? distance : -distance))
            }
            return
        }
        let t = min(1,(now-motionTime)/duration)
        let progress = t - 0.32*sin(2 * .pi*t)/(2 * .pi)
        moveTrack(t == 1 ? goal : start+(goal-start)*progress)
        if t == 1 {sliding = false}
    }
    private func resetTrack() {
        wheelDrive = false
        trackSound?.stop()
        goal = choc.rounded()
        choc = goal
        notch = Int(goal)
        dragged = false
    }

    // Keep the same desktop center when switching between the strip and square toys.
    private func fitPanel() {
        guard let w = window else {return}
        let targetSize = kind == 3 ? trackSize : NSSize(width:size,height:size)
        let old = w.frame
        guard old.size != targetSize else {return}
        var f = NSRect(x:old.midX-targetSize.width/2,y:old.midY-targetSize.height/2,
                       width:targetSize.width,height:targetSize.height)
        if let screen = NSScreen.screens.first(where:{$0.frame.contains(NSPoint(x:old.midX,y:old.midY))}) {
            let area = screen.visibleFrame
            f.origin.x = max(area.minX,min(area.maxX-f.width,f.minX))
            f.origin.y = max(area.minY,min(area.maxY-f.height,f.minY))
        }
        w.setFrame(f,display:false)
    }
    func loadToy(){
        fitPanel()
        resetTrack()
        if kind == 3 && trackSound == nil {trackSound = RatchetOutput("choc",count:14)}
        tick?.invalidate(); tick = nil; parkBead()
        held = false; speed = 0; rollerSpeed = 0; rubUntil = 0
        rub?.stop()
        var dial = ["body","rotor","hub","bead"]
        for prefix in ["rim","axis"] { for i in 0..<32 {dial.append(prefix+String(i))} }
        let roller = ["rollerFrame","burnish"] + (0..<24).map {"knurl"+String($0)}
        let names = [roller,dial,["spade0","heart0","spade1","heart1","spade2","heart2"],["chocTrack","chocTop"]][kind]
        images = names.map(texture)
        polish = prefs.double(forKey:"rollerWear")
        rub?.numberOfLoops = -1
        sliding = false; position = target
        lift.forEach{$0.stop()}
        sounds.flatMap{$0}.forEach{$0.stop()}; ratchet?.stop()
        if kind == 1 {
            if ratchet == nil {ratchet = RatchetOutput()}
            sounds[0].forEach{$0.enableRate = true}
        }

        setupParts()
    }
    override func acceptsFirstMouse(for event:NSEvent?) -> Bool { true }
    // One layer per moving part. Decode once at the maximum displayed resolution.
    private let parts = (0..<6).map { _ in CALayer() }
    private var currentFrames = Array(repeating:-1,count:6)
    private func texture(_ name:String)->CGImage {
        let source = CGImageSourceCreateWithURL(asset(name,"png") as CFURL,nil)!
        let options: [CFString:Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways:true,
            kCGImageSourceThumbnailMaxPixelSize: name=="rotor" || name.hasPrefix("choc") ? 416 : 288,
            kCGImageSourceShouldCacheImmediately:true
        ]
        return CGImageSourceCreateThumbnailAtIndex(source,0,options as CFDictionary)!
    }
    private func setupParts(){
        wantsLayer = true
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for p in parts {
            if p.superlayer == nil {layer?.addSublayer(p)}
            p.contents = nil
            p.setAffineTransform(.identity)
            p.frame = bounds
            p.opacity = 1
        }
        currentFrames = Array(repeating:-1,count:6)
        let s = bounds.width
        if kind == 3 {
            for i in 0...1 {
                show(i,i)
                parts[i].bounds=CGRect(x:0,y:0,width:s*0.74,height:s*0.296)
                parts[i].setAffineTransform(CGAffineTransform(rotationAngle:tilt))
            }
        } else if kind == 2 {
            for p in parts.prefix(4) {p.bounds=CGRect(x:0,y:0,width:s*0.66,height:s*0.784)}
        } else {
            show(0,0)
            if kind == 0 {
                let frame = CGRect(x:0.345*s,y:0.24*s,width:0.31*s,height:0.52*s)
                parts[1].frame=frame; parts[2].frame=frame
                show(2,1)
            } else {
                parts[1].frame = bounds.insetBy(dx:s*0.175,dy:s*0.175)
                parts[2].frame = bounds.insetBy(dx:s*0.415,dy:s*0.415)
                show(3,1);show(4,3);show(5,2)
                parts[4].bounds=CGRect(x:0,y:0,width:s*0.113,height:s*0.113)
                parts[5].bounds=CGRect(x:0,y:0,width:s*0.30,height:s*0.30)
                parts[5].position=CGPoint(x:s*(0.5+0.373*cos(-0.375)),y:s*(0.5+0.373*sin(-0.375)))
            }
        }
        CATransaction.commit()
        renderParts()
    }
    private func show(_ part:Int,_ frame:Int){
        if currentFrames[part] != frame {
            parts[part].contents = images[frame]
            currentFrames[part] = frame
        }
    }
    private func renderParts(){
        let s=bounds.width
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        if kind == 0 {
            show(1,2+Int(((rollerPhase+1)*24).rounded())%24)
            parts[2].opacity = Float(polish)
        } else if kind == 1 {
            func phase(_ steps:Double)->Int {Int((angle*steps / .pi).rounded()) & 31}
            show(1,4+phase(256));show(2,36+phase(64))
            parts[3].setAffineTransform(CGAffineTransform(rotationAngle:angle))
            parts[4].position=CGPoint(x:s*(0.5+beadRadius*cos(beadAngle)),y:s*(0.5+beadRadius*sin(beadAngle)))
        } else if kind == 3 {
            let offset = choc/stroke*0.137
            for i in 0...1 {
                let sign = i == 0 ? -1.0 : 1.0
                parts[i].position=CGPoint(x:s*(0.5+sign*(cos(tilt)*offset-0.003)),
                                          y:bounds.midY+s*sign*(sin(tilt)*offset+0.012))
            }
        } else {
            let open=(position+1)*0.5
            let blend=min(2,max(0,open*2))
            let j=min(1,Int(blend))
            for i in 0...1 {
                let sign = i == 0 ? -1.0 : 1.0
                let center=CGPoint(x:s*(0.5+sign*(0.014+open*0.092)),y:s*(0.5+sign*(0.009+open*0.016)))
                let rotation=CGAffineTransform(rotationAngle:0.095-sign*(0.012+0.127*open))
                for k in 0...1 {
                    let idx=i*2+k
                    show(idx,i+(j+k)*2)
                    parts[idx].position=center
                    parts[idx].setAffineTransform(rotation)
                    parts[idx].opacity = k == 0 ? 1 : Float(blend-Double(j))
                }
            }
        }
    }
    private var reducedRefresh = false
    private func scheduleFrames(slow:Bool) {
        reducedRefresh = slow
        tick?.invalidate()
        let interval = slow ? 1.0/30 : 1.0/60
        let timer = Timer(timeInterval:interval,repeats:true){[weak self] timer in
            guard let self else {timer.invalidate();return}
            self.stepAnimation(timer)
        }
        timer.tolerance = interval*0.09
        tick = timer
        RunLoop.main.add(timer,forMode:.common)
    }
    func animate(){
        if tick == nil {
            beadTime = now; previousAngle = angle
            scheduleFrames(slow:false)
        } else if reducedRefresh {
            scheduleFrames(slow:false)
        }
    }
    private func stepAnimation(_ timer: Timer){
            if self.kind == 1 {
                if !self.held && self.speed != 0 { self.advanceSpin() }
                self.advanceBead()
            }
            if self.kind == 2 {self.updateSlider()}
            if self.kind == 3 {advanceTrack()}
            if self.kind == 0 {self.runRoller()}
            if self.rollerSpeed == 0 && (self.held || self.speed == 0) && !self.rolling && !self.sliding {
                self.rub?.stop()
                if self.kind == 0 {self.save()}
                timer.invalidate()
                self.tick = nil
            }
            self.renderParts()
            if tick != nil && !held && !reducedRefresh {
                let slowDial = kind == 1 && abs(speed)<0.018 && abs(beadSpeed)<1.5
                if slowDial || (kind == 0 && abs(rollerSpeed)<2) {scheduleFrames(slow:true)}
            }
    }
    func save(){ prefs.set(polish,forKey:"rollerWear") }
    override func mouseDown(with event:NSEvent){
        moving = event.modifierFlags.contains(.option)
        if moving {
            dragAnchor = event.locationInWindow
            held = false
            return
        }
        last = event.locationInWindow
        held = true
        if kind == 1 {speed = 0; lastMove = event.timestamp; return}
        if kind == 3 {
            sliding = false
            start = choc
            goal = choc
            dragged = false
            return
        }
        if kind == 2 {
            grip = last.x
            locked = sliding
            return
        }
        rollerSpeed = 0; rubUntil = 0; lastStroke = now
        rub?.stop()
    }
    private var lastFrame = 0.0
    private var rubUntil = 0.0
    private let maxSpin = 0.52
    private let wheelLimit = 0.42
    private let singleStep = 0.32
    override func scrollWheel(with event:NSEvent){
        guard event.momentumPhase.isEmpty else {return}
        let y = event.scrollingDeltaY
        let raw = kind == 2 || abs(y) >= abs(event.scrollingDeltaX) ? y : event.scrollingDeltaX
        wheel(raw, inverted:event.isDirectionInvertedFromDevice, precise:event.hasPreciseScrollingDeltas, point:event.locationInWindow)
    }
    func wheel(_ raw:Double, inverted:Bool, precise:Bool, point:NSPoint){
        guard !held && !moving && raw != 0 else {return}
        let delta = inverted ? -raw : raw
        switch kind {
        case 0:
            last = point
            rubUntil = now + 0.16
            pushRoller((delta > 0 ? 1 : -1) * (precise ? min(17,6+abs(delta)*0.85) : 13))
        case 1:
            let direction = delta > 0 ? 1.0 : -1.0
            let prior = max(0,speed*direction)
            if speed == 0 {lastFrame = now}
            speed = direction * min(wheelLimit,max(singleStep,prior + (precise ? 0.004*abs(delta) : 0.08*abs(delta))))
            if tick == nil {lastFrame = now}
            animate()
        case 3:
            pushTrack(delta < 0 ? 1 : -1)
        default:
            let end = delta < 0 ? 1.0 : -1.0
            if end != target { snapTo(end) }
        }
    }
    private func advanceSpin(){
        let time = now
        let dt = max(0,min(5,time-lastFrame))
        lastFrame = time
        let initial = min(abs(speed),maxSpin)
        let drag = singleStep / Double(inertia)
        let remaining = max(0,initial-drag*dt)
        let sign = speed < 0 ? -1.0 : 1.0
        turn(sign * (initial+remaining)*30*min(dt,initial/drag))
        speed = sign*remaining
        if remaining == 0 {angle = round(angle*12 / .pi) * .pi/12}
    }
    override func mouseDragged(with event:NSEvent){
        if moving {
            guard let w = window else {return}
            let point = w.convertPoint(toScreen:event.locationInWindow)
            w.setFrameOrigin(NSPoint(x:point.x-dragAnchor.x,y:point.y-dragAnchor.y))
            return
        }
        let p = event.locationInWindow
        if kind == 3 {
            guard held else {return}
            let dx = p.x-last.x, dy = p.y-last.y
            guard dragged || hypot(dx,dy)>1.5 else {return}
            dragged = true
            let travel = abs(dy)>abs(dx) ? dy : dx
            moveTrack(start+travel*stroke/(bounds.width*0.19))
            renderParts()
            return
        }
        if kind == 2 {
            if locked {
                if sliding {grip = p.x;return}
                guard (p.x-grip)*target < -2 else {if (p.x-grip)*target > 0 {grip = p.x};return}
                locked = false
            }
            let travel = max(0,(grip-p.x)*target/(bounds.width*0.27))
            position = target*(1-1.5*min(0.23,travel))
            if travel >= 0.23 {snapTo(-target);grip = p.x}
            renderParts()
            return
        }
        if kind == 1 {
            let x = bounds.midX, y = bounds.width*0.5
            defer {last = p}
            guard min(hypot(p.x-x,p.y-y),hypot(last.x-x,last.y-y)) > x*0.14 else {speed = 0;return}
            let delta = atan2(p.y-y,p.x-x)-atan2(last.y-y,last.x-x)
            let amount = atan2(sin(delta),cos(delta))
            let now = event.timestamp
            let dt = min(0.05,max(0.005,now-lastMove))
            let instantaneous = max(-maxSpin,min(maxSpin,amount/(60*dt)))
            let w = instantaneous*speed < 0 || now-lastMove>0.08 ? 1.0 : 0.52
            speed = speed*(1-w)+instantaneous*w
            animate()
            turn(amount)
            lastMove = now
            return
        }
        let dy = p.y-last.y
        last = p
        guard abs(dy) > 0.01 else {return}
        let t = now
        let dt = min(0.06,max(1.0/240,t-lastStroke))
        lastStroke = t
        pushRoller(dy/(7.18*dt))
    }
    override func mouseUp(with event:NSEvent){
        if moving {
            moving = false
            if let w = window {
                let frame = w.frame
                let center = NSPoint(x:frame.midX,y:frame.midY)
                if NSScreen.screens.contains(where:{$0.visibleFrame.contains(center)}) {
                    Placement.remember(w)
                } else {
                    w.setFrame(Placement.restore(size:size,screens:NSScreen.screens.map{$0.visibleFrame},primary:NSScreen.main!.visibleFrame,panel:frame.size),display:true)
                    fitPanel()
                }
            }
            return
        }
        if kind == 3 && held {
            if dragged {
                glide(to:choc.rounded())
            } else {
                let side = last.x < bounds.midX ? -stroke : stroke
                glide(to:choc == side ? 0 : side)
            }
        }
        if kind == 2 && held && !sliding {
            if !locked && abs(event.locationInWindow.x-last.x)<3 {snapTo(-target)}
            else {position = target; renderParts()}
        }
        held = false; moving = false
        if kind == 0 && now-lastStroke > 0.055 {rollerSpeed = 0}
        if kind == 1 {
            lastFrame = now
            if tick == nil || event.timestamp-lastMove>0.065 {speed = 0}
            speed = min(maxSpin,max(-maxSpin,speed))
        }
        if kind == 0 {save()}
        if speed != 0 || rolling || sliding || rollerSpeed != 0 {animate()}
    }
    override func rightMouseDown(with event:NSEvent){
        NSMenu.popUpContextMenu(toyMenu(),with:event,for:self)
    }
    let status = NSStatusBar.system.statusItem(withLength:NSStatusItem.squareLength)
    func setupStatus(){
        let symbol = NSImage(size:NSSize(width:18,height:18),flipped:false){ _ in
            var offset = AffineTransform()
            offset.translate(x: -5.5,y: -5.5)
            (offset as NSAffineTransform).concat()
            drawDisc(0.29,.black)
            return true
        }
        symbol.isTemplate = true
        if let button = status.button {
            button.image = symbol
            button.target = self
            button.action = #selector(statusAction(_:))
            button.sendAction(on:[.leftMouseUp,.rightMouseUp])
            button.setAccessibilityLabel("赛博盘盘")
        }
        updateStatus()
    }
    func updateStatus(){
        status.button?.toolTip = (window?.isVisible == true ? "隐藏" : "显示")+"赛博盘盘 · 右键打开菜单"
    }
    func togglePanel(){
        guard let w = window else {return}
        if w.isVisible && !NSApp.isHidden {
            save()
            resetTrack()
            tick?.invalidate(); tick = nil; parkBead()
            held = false; moving = false; sliding = false
            rollerSpeed = 0; rubUntil = 0; speed = 0; position = target
            rub?.stop(); lift.forEach{$0.stop()}; sounds.flatMap{$0}.forEach{$0.stop()}; ratchet?.stop()
            w.orderOut(nil)
        } else {
            if NSApp.isHidden { NSApp.unhide(nil) }
            if !NSScreen.screens.contains(where:{$0.visibleFrame.intersects(w.frame)}),let f = NSScreen.main?.visibleFrame {
                w.setFrameOrigin(NSPoint(x:f.maxX-w.frame.width-26,y:f.minY+12))
            }
            renderParts()
            w.orderFrontRegardless()
        }
        updateStatus()
    }
    @objc func statusAction(_ sender:NSStatusBarButton){
        if let e = NSApp.currentEvent, e.type == .rightMouseUp || e.modifierFlags.contains(.control) {
            let menu = toyMenu()
            menu.popUp(positioning:nil,at:NSPoint(x:0,y:sender.bounds.maxY+4),in:sender)
        } else { togglePanel() }
    }
    func toyMenu()->NSMenu{
        let m = NSMenu()
        func item(_ title:String,_ tag:Int,_ checked:Bool=false){
            let it = m.addItem(withTitle:title,action:#selector(selectItem(_:)),keyEquivalent:"")
            it.tag = tag; it.target = self
            it.state = checked ? .on : .off
        }
        m.addItem(withTitle:["上下拖动或滚动","绕圈拖动或滚动","下滚展开 · 上滚吸合","左右推或滚动 · 点两端推开，再点回中"][kind]+" · ⌥ 拖动换位置",action:nil,keyEquivalent:"")
        m.addItem(.separator())
        for (i,title) in ["金属滚轮","金属拨轮","磁吸卡牌","TUIP 推牌"].enumerated(){item(title,i,kind==i)}
        m.addItem(.separator())
        addSlider(to:m)
        if kind == 1 {addSlider(to:m,spin:true)}
        item("静音",4,muted)
        muteItem = m.item(withTag:4)
        m.addItem(.separator())
        item(window?.isVisible == true ? "隐藏盘盘" : "显示盘盘",6)
        item("退出赛博盘盘",5)
        return m
    }
    @objc func selectItem(_ sender:NSMenuItem){
        switch sender.tag {
        case 0...3:
            save(); kind = sender.tag; prefs.set(kind,forKey:"toy"); loadToy()
            if window?.isVisible == false {togglePanel()}
        case 6: togglePanel()
        case 4:
            trackSound?.stop()
            muted.toggle(); prefs.set(muted,forKey:"mute")
            rub?.stop(); lift.forEach{$0.stop()}; sounds.flatMap{$0}.forEach{$0.stop()}; ratchet?.stop()
        default: save(); NSApp.terminate(nil)
        }
    }
}
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldHandleReopen(_ sender:NSApplication, hasVisibleWindows flag:Bool) -> Bool {
        if !win.isVisible {rock.togglePanel()}
        else {win.orderFrontRegardless()}
        return true
    }
    func applicationWillTerminate(_ notification:Notification) {rock.save()}
}
let delegate = AppDelegate()
app.delegate = delegate
let area = NSScreen.main!.visibleFrame
let size:CGFloat = 138
let trackSize = NSSize(width:180,height:88)
let previewTrack = CommandLine.arguments.contains("--tuip")
let frame = Placement.restore(size:size,screens:NSScreen.screens.map{$0.visibleFrame},primary:area,panel:previewTrack || prefs.integer(forKey:"toy")==3 ? trackSize : nil)
let win = NSPanel(contentRect:frame,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
win.backgroundColor = .clear
win.isOpaque = false
win.hasShadow = false
win.level = .floating
win.hidesOnDeactivate = false
win.isMovableByWindowBackground = false
win.isMovable = false
win.isRestorable = false
win.collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary,.ignoresCycle]
let rock = Toy(frame:NSRect(origin:.zero,size:frame.size))
win.contentView = rock
if !prefs.bool(forKey:"cardsIntroduced") {
    rock.kind = 2
    prefs.set(2,forKey:"toy")
    prefs.set(true,forKey:"cardsIntroduced")
}
if !prefs.bool(forKey:"dial16") {
    rock.kind = 1
    prefs.set(1,forKey:"toy")
    prefs.set(true,forKey:"dial16")
}
if !prefs.bool(forKey:"rollerIntroduced") {
    rock.kind = 0
    prefs.set(0,forKey:"toy")
    prefs.set(true,forKey:"rollerIntroduced")
}
if previewTrack {rock.kind = 3}
rock.loadToy()
win.orderFrontRegardless()
rock.setupStatus()
app.run()
