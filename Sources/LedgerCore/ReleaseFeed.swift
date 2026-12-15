import Foundation
import CryptoKit

public struct ReleaseFeed {
    public static let repository = "https://github.com/lxshwyan/NightLedger"
    public static let endpoint = URL(string:"https://api.github.com/repos/lxshwyan/NightLedger/releases?per_page=100")!

    private struct Release: Decodable {
        let tag_name:String, draft:Bool, prerelease:Bool
        let assets:[Asset]
    }
    private struct Asset: Decodable {
        let name:String, state:String, size:Int, browser_download_url:String
        let digest:String?
    }
    public struct Package {
        public let version:String, url:URL, sha256:String, size:Int, preview:Bool
        public var name:String {url.lastPathComponent}
        public var notes:URL {URL(string:repository+"/releases/tag/v"+version)!}

        public func matches(_ data:Data)->Bool {
            guard data.count == size else {return false}
            return SHA256.hash(data:data).map{String(format:"%02x",$0)}.joined() == sha256
        }
    }

    public enum Issue:Error { case invalidVersion, missingPackage, invalidDigest, empty }
    private static func parts(_ version:String)->[Int]? {
        let fields=version.split(separator:".",omittingEmptySubsequences:false)
        guard fields.count == 3 else{return nil}
        let values=fields.compactMap{Int($0)}
        guard values.count == 3, values.allSatisfy({$0>=0}), values.map(String.init).joined(separator:".")==version else{return nil}
        return values
    }

    public static func latest(_ data:Data, current:String, previews:Bool, architecture:String)throws ->Package? {
        guard let installed=parts(current) else{throw Issue.invalidVersion}
        let releases=try JSONDecoder().decode([Release].self,from:data)
        let candidates=releases.filter{!$0.draft && (previews || !$0.prerelease) && $0.tag_name.hasPrefix("v")}
            .compactMap{release -> (Release,[Int])? in
                guard let numbers=parts(String(release.tag_name.dropFirst())) else{return nil}
                return (release,numbers)
            }
        guard let (release,numbers)=candidates.max(by:{$0.1.lexicographicallyPrecedes($1.1)}) else{throw Issue.empty}
        guard installed.lexicographicallyPrecedes(numbers) else{return nil}
        let version=String(release.tag_name.dropFirst())
        let name="NightLedger-\(version)-macOS-\(architecture).dmg"
        let source=repository+"/releases/download/v"+version+"/"+name
        guard let asset=release.assets.first(where:{$0.name==name && $0.state=="uploaded"}),
              (1...100_000_000).contains(asset.size), asset.browser_download_url==source,
              let url=URL(string:source) else{throw Issue.missingPackage}
        guard let hash=asset.digest, hash.hasPrefix("sha256:"), hash.count==71,
              hash.dropFirst(7).allSatisfy({$0.isASCII && $0.isHexDigit}) else{throw Issue.invalidDigest}
        return Package(version:version,url:url,sha256:String(hash.dropFirst(7)).lowercased(),size:asset.size,preview:release.prerelease)
    }
}
