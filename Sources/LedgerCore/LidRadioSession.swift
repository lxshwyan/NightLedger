import Foundation

/// One sleep cycle. Off/On notifications describe adapter availability, not who changed it.
public struct LidRadioSession {
    public enum Step: Equatable {case none, close, alreadyOff, unknown, retry, observeOnly, stillOn}
    public private(set) var active=false
    private var mayRetry=false, retried=false, reportedOn=false, reportedMismatch=false
    public init(){}
    public mutating func begin(current:Bool?,lastOpen:Bool?,owed:Bool)->Step {
        guard !active else{return .none}
        active=true;mayRetry = owed || current == true || lastOpen == true
        if owed{return resumed(current:current)}
        switch current {case true:return .close;case false:return .alreadyOff;default:return .unknown}
    }
    public mutating func resumed(current:Bool?)->Step {
        guard active,current == true else{return .none}
        if mayRetry && !retried {retried=true;return .retry}
        if !reportedOn {reportedOn=true;return mayRetry ? .stillOn:.observeOnly}
        return .none
    }
    public mutating func firstDisagreement()->Bool {
        guard active,!reportedMismatch else{return false}
        reportedMismatch=true;return true
    }
    public mutating func end(){self=Self()}
}
