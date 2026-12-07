import Foundation

public enum AppMatchMode:String { case running, frontmost }
public enum AppAwakeState:Equatable {
    case off, noApps, paused, sleeping, awaitingPower, waiting, matched([String]), failed
}
public enum AppAwakePolicy{
    public static func state(enabled:Bool, apps:[String], mode:AppMatchMode, external:Bool?, awake:Bool,
                             pausedUntil:Date?, now:Date, running:Set<String>, frontmost:String?)->AppAwakeState {
        guard enabled else{return .off}
        guard !apps.isEmpty else{return .noApps}
        if let limit=pausedUntil,limit>now{return .paused}
        guard awake else{return .sleeping}
        guard external==true else{return .awaitingPower}
        let matches=apps.filter{running.contains($0) && (mode == .running || $0 == frontmost)}
        return matches.isEmpty ? .waiting : .matched(matches)
    }
}
