import Foundation

public enum BatteryNotice:String,CaseIterable {case low, target
    public var choices:[Int] { self == .low ? [10,15,20,25,30] : [75,80,85,90,95,100] }
    public var baseline:Int { self == .low ? 20:80 }
    public func threshold(_ n:Int) -> Int {choices.contains(n) ? n:baseline}
    // Latch each notification while within its threshold band. Two points of
    // hysteresis prevent a rounding fluctuation from generating another alert.
    public func transition(level:Int, external:Bool, limit:Int, latched:Bool) -> (send:Bool, latch:Bool) {
        guard (0...100).contains(level) else {return(false,latched)}
        guard external == (self == .target) else {return(false,false)}
        let delta = self == .low ? limit-level : level-limit
        if delta >= 0 {return (!latched,true)}
        return (false,latched && delta > -2)
    }
}
