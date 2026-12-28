import PVLibrary
import PVMediaCache

public extension PVGame {
    var trueArtworkURL: String {
        return (customArtworkURL.isEmpty) ? originalArtworkURL : customArtworkURL
    }
    
    public func fetchArtworkFromCache() async -> ArtworkDownsampler.PlatformImage?  {
        let trueArtworkURL = self.trueArtworkURL
        return await PVMediaCache.shareInstance().image(forKey: trueArtworkURL)
    }
}
