import CoreBluetooth

/// Listen only for state transitions. No scan, peripheral connection, timer or wake assertion.
final class RadioObserver:NSObject,CBCentralManagerDelegate{
    private var manager:CBCentralManager?
    var updated:((Bool?)->Void)?
    func start(request:Bool){
        guard manager == nil else{return}
        guard CBManager.authorization == .allowedAlways || (request && CBManager.authorization == .notDetermined) else{return}
        manager=CBCentralManager(delegate:self,queue:.main,options:[CBCentralManagerOptionShowPowerAlertKey:false])
    }
    var observing:Bool{manager != nil && CBManager.authorization == .allowedAlways}
    func stop(){manager?.delegate=nil;manager=nil}
    func centralManagerDidUpdateState(_ central:CBCentralManager){
        switch central.state{case .poweredOn:updated?(true);case .poweredOff:updated?(false);default:updated?(nil)}
    }
}
