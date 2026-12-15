import Foundation

/// Bounded device-local diagnostic events. No device name, account, SSID or process details.
public struct RuleEvent:Codable,Equatable {
    public enum Radio:String,Codable {case bluetooth,wifi}
    public enum Result:String,Codable {
        case disabled, skipped, unknown, closed, closeFailed, retryClosed, stillOn
        case restored, alreadyOn, restoreFailed
    }
    public let radio:Radio
    public let result:Result
    public let time:TimeInterval
    public init(_ radio:Radio,_ result:Result,at:Date) {
        self.radio=radio;self.result=result;time=at.timeIntervalSince1970
    }
}

public struct RuleTrace:Codable {
    public private(set) var events:[RuleEvent]=[]
    public init(){}
    public mutating func record(_ radio:RuleEvent.Radio,_ result:RuleEvent.Result,at date:Date = Date()) {
        let entry=RuleEvent(radio,result,at:date)
        events.append(entry)
        events=Array(events.filter{$0.time >= entry.time-8*86400}.suffix(512))
    }
    public mutating func remove(start:Date,end:Date) {
        events.removeAll{$0.time >= start.timeIntervalSince1970-60 && $0.time <= end.timeIntervalSince1970+60}
    }
}
