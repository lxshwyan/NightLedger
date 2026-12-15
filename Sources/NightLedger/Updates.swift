import SwiftUI
import LedgerCore

@MainActor final class Updates:ObservableObject {
    static let version=Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "0.0.0"
    static let isPreview=Bundle.main.object(forInfoDictionaryKey:"NightLedgerPreview") as? Bool ?? false
    @Published private(set) var busy=false
    @Published private(set) var package:ReleaseFeed.Package?
    @Published private(set) var installer:URL?
    @Published private(set) var status="检查 GitHub 上的正式版和测试版"
    @Published private(set) var automatic=UserDefaults.standard.bool(forKey:"update.auto")
    @Published private(set) var previews=UserDefaults.standard.object(forKey:"update.previews") as? Bool ?? Updates.isPreview
    private let session:URLSession = {
        let c=URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest=20
        c.timeoutIntervalForResource=120
        c.httpCookieStorage=nil
        c.urlCache=nil
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration:c)
    }()
    private let prefs=UserDefaults.standard
    private var task:Task<Void,Never>?

    func setAutomatic(_ value:Bool) {
        automatic=value
        prefs.set(value,forKey:"update.auto")
        if value { checkIfDue() }
    }
    func setPreviews(_ value:Bool) {
        guard !busy else{return}
        previews=value
        prefs.set(value,forKey:"update.previews")
        installer=nil;package=nil
        prefs.removeObject(forKey:"update.last")
        status=value ? "包含测试版，点击重新检查" : "仅检查正式版"
    }
    func checkIfDue() {
        guard automatic else{return}
        if let last=prefs.object(forKey:"update.last") as? Date, Date().timeIntervalSince(last)<86400 {return}
        check()
    }

    func check() {
        guard !busy else{return}
        let previous=package
        package=nil
        busy=true; status="正在检查更新…"
        prefs.set(Date(),forKey:"update.last")
        task=Task {
            defer {busy=false;task=nil}
            do {
                var request=URLRequest(url:ReleaseFeed.endpoint)
                request.setValue("NightLedger/"+Self.version,forHTTPHeaderField:"User-Agent")
                request.setValue("application/vnd.github+json",forHTTPHeaderField:"Accept")
                let (data,response)=try await session.data(for:request)
                try Task.checkCancellation()
                guard let http=response as? HTTPURLResponse,http.statusCode==200,http.url?.host=="api.github.com" else{
                    status="GitHub 暂时不可用，请稍后重试";return
                }
                #if arch(arm64)
                let arch="arm64"
                #else
                let arch="x86_64"
                #endif
                let found=try ReleaseFeed.latest(data,current:Self.version,previews:previews,architecture:arch)
                if previous?.sha256 != found?.sha256 || previous?.url != found?.url {installer=nil}
                package=found
                if let found {status="发现 "+found.version+(found.preview ? " 测试版" : " 正式版")}
                else {status="没有更新的版本"}
            } catch ReleaseFeed.Issue.empty {status=previews ? "暂无可用版本" : "尚未发布正式版"}
            catch is ReleaseFeed.Issue {status="新版缺少适用的安装包或校验值，请查看发布页"}
            catch {status=Task.isCancelled ? "检查已取消":"无法检查更新，请检查网络后重试"}
        }
    }

    func download() {
        guard !busy, let package else{return}
        busy=true; status="正在下载并校验…"
        task=Task {
            defer {busy=false;task=nil}
            do {
                let (url,response)=try await session.download(from:package.url)
                defer {try? FileManager.default.removeItem(at:url)}
                try Task.checkCancellation()
                guard (response as? HTTPURLResponse)?.statusCode==200,response.url?.scheme=="https",
                      ["github.com","release-assets.githubusercontent.com","objects.githubusercontent.com"].contains(response.url?.host ?? "")
                else{throw URLError(.badServerResponse)}
                let matches=try await Task.detached(priority:.utility){
                    guard try url.resourceValues(forKeys:[.fileSizeKey]).fileSize == package.size else{return false}
                    return package.matches(try Data(contentsOf:url,options:.mappedIfSafe))
                }.value
                try Task.checkCancellation()
                guard matches else{status="文件校验失败，已丢弃下载。请重新检查更新。";return}
                let directory=try FileManager.default.url(for:.downloadsDirectory,in:.userDomainMask,appropriateFor:nil,create:true)
                var target=directory.appendingPathComponent(package.name)
                if FileManager.default.fileExists(atPath:target.path) {
                    target=directory.appendingPathComponent("NightLedger-"+package.version+"-"+UUID().uuidString.prefix(8)+".dmg")
                }
                try FileManager.default.moveItem(at:url,to:target)
                installer=target
                status="已下载到「下载」文件夹，SHA-256 校验通过"
            } catch {status=Task.isCancelled ? "下载已取消":"下载未完成，请检查网络和磁盘空间后重试"}
        }
    }

    func cancel(){task?.cancel()}
    func reveal(){
        guard let installer else{return}
        guard FileManager.default.fileExists(atPath:installer.path) else{self.installer=nil;status="文件已移动，请重新下载";return}
        NSWorkspace.shared.activateFileViewerSelecting([installer])
    }
}

struct UpdatePanel:View {
    @ObservedObject var updates:Updates
    @Environment(\.dismiss) private var dismiss
    var body:some View {
        VStack(alignment:.leading,spacing:17) {
            HStack(spacing:12) {
                Image(nsImage:NSApp.applicationIconImage).resizable().frame(width:50,height:50)
                VStack(alignment:.leading,spacing:4) {
                    Text("眠迹 "+Updates.version+(Updates.isPreview ? " 测试版":"")).font(.title2.bold())
                    HStack {
                        if updates.busy {ProgressView().controlSize(.small)}
                        Text(updates.status).hint()
                    }
                }
            }
            VStack(alignment:.leading,spacing:12) {
                Toggle("每天自动检查更新",isOn:Binding(get:{updates.automatic},set:updates.setAutomatic))
                Toggle("包含测试版",isOn:Binding(get:{updates.previews},set:updates.setPreviews))
                Text("只向 GitHub 查询版本，不上传睡眠数据。下载前由你确认。").hint()
            }.disabled(updates.busy).panel()
            if let package=updates.package {
                Link("查看 "+package.version+" 的更新内容",destination:package.notes)
                Text("打开安装包，退出眠迹后将新版拖入原安装位置并替换。历史和设置会保留。").hint()
            }
            HStack {
                Link("所有版本",destination:URL(string:ReleaseFeed.repository+"/releases")!)
                Spacer()
                if updates.busy {Button("取消",action:updates.cancel)}
                else {
                    Button("重新检查",action:updates.check)
                    if updates.package != nil && updates.installer != nil {Button("在访达中显示",action:updates.reveal)}
                    else if updates.package != nil {Button("下载更新",action:updates.download).buttonStyle(.borderedProminent)}
                }
                Button("完成"){dismiss()}.keyboardShortcut(.cancelAction)
            }
        }.padding(24).frame(width:480).background(paper).foregroundStyle(ink)
        .onAppear { if updates.package == nil { updates.check() } }
    }
}
