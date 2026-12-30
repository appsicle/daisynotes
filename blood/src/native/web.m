// Network and preview images for the search sidebar. No cookies, redirects, or browser state.
#import <Foundation/Foundation.h>
#import <ImageIO/ImageIO.h>
#import <Security/Security.h>
#import <netdb.h>
#import <dlfcn.h>
#import <arpa/inet.h>

extern void daisy_deliver(uint32_t, uint32_t, const void *, size_t);
static NSString *string(id s) { return [s isKindOfClass:NSString.class] ? s : @""; }
static NSString *clean(NSString *s) {
    return [[s stringByReplacingOccurrencesOfString:@"\\s+" withString:@" " options:NSRegularExpressionSearch range:NSMakeRange(0,s.length)] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
}
static NSDictionary *account(void) {
    return @{(id)kSecClass:(id)kSecClassGenericPassword, (id)kSecAttrService:@"com.daisynotes.editor.exa", (id)kSecAttrAccount:@"search"};
}
// A local developer build has a different ad-hoc signature after every compile.
// The test runner can supply a temporary credential without putting it in argv.
static NSString *sessionKey(void) {
    static NSString *key;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSDictionary *env = NSProcessInfo.processInfo.environment;
        NSString *path = env[@"DAISYNOTES_TEST_EXA_FILE"];
        if (![env[@"DAISYNOTES_DATA_DIR"] length] || !path.length) return;
        NSString *raw = [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:nil];
        NSString *candidate = [raw stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (candidate.length >= 16 && candidate.length <= 256 &&
            [candidate rangeOfString:@"^[a-zA-Z0-9_-]+$" options:NSRegularExpressionSearch].location != NSNotFound)
            key = candidate;
    });
    return key;
}
uint32_t daisy_exa_exists(void) {
    if (sessionKey()) return 1;
    return SecItemCopyMatching((__bridge CFDictionaryRef)account(),NULL)==errSecSuccess;
}
uint32_t daisy_exa_write(const uint8_t *key, size_t n) {
    if (!n) {
        OSStatus rc = SecItemDelete((__bridge CFDictionaryRef)account());
        return rc == errSecSuccess || rc == errSecItemNotFound;
    }
    if (n < 16 || n > 256) return 0;
    for (size_t i=0;i<n;i++) if (!isalnum(key[i]) && key[i]!='-' && key[i]!='_') return 0;
    NSDictionary *data = @{(id)kSecValueData:[NSData dataWithBytes:key length:n]};
    OSStatus rc = SecItemUpdate((__bridge CFDictionaryRef)account(),(__bridge CFDictionaryRef)data);
    if (rc == errSecItemNotFound) {
        NSMutableDictionary *q = [account() mutableCopy];
        [q addEntriesFromDictionary:data];
        rc = SecItemAdd((__bridge CFDictionaryRef)q,NULL);
    }
    return rc == errSecSuccess;
}
static NSString *exaKey(void) {
    NSMutableDictionary *q = [account() mutableCopy];
    q[(id)kSecReturnData] = @YES;
    q[(id)kSecUseAuthenticationUI] = (id)kSecUseAuthenticationUIFail;
    CFTypeRef value = NULL;
    // The classic macOS keychain ignores kSecUseAuthenticationUIFail on ad-hoc rebuilds.
    // Never let a background lookup wait for a password prompt.
    OSStatus rc;
    @synchronized (@"com.daisynotes.exa.read") {
        Boolean allowed = false;
        if (SecKeychainGetUserInteractionAllowed(&allowed) != errSecSuccess) return nil;
        if (allowed && SecKeychainSetUserInteractionAllowed(false) != errSecSuccess) return nil;
        rc = SecItemCopyMatching((__bridge CFDictionaryRef)q,&value);
        if (allowed) SecKeychainSetUserInteractionAllowed(true);
    }
    if (rc != errSecSuccess) return nil;
    return [[NSString alloc] initWithData:CFBridgingRelease(value) encoding:NSUTF8StringEncoding];
}

// Only request ordinary public HTTPS sites for previews.
static BOOL publicSite(NSURL *u) {
    if (![u.scheme.lowercaseString isEqual:@"https"] || u.user || u.password ||
        (u.port && u.port.integerValue!=443) || ![u.host containsString:@"."] || [u.host hasSuffix:@".local"]) return NO;
    struct addrinfo *list = NULL;
    if (getaddrinfo(u.host.UTF8String,NULL,NULL,&list)) return NO;
    BOOL ok = YES;
    for(struct addrinfo *p=list;p;p=p->ai_next) {
        if (p->ai_family == AF_INET6) {
            const struct in6_addr *v=&((struct sockaddr_in6 *)p->ai_addr)->sin6_addr;
            if ((v->s6_addr[0]&0xe0)!=0x20) ok=NO;
        } else if (p->ai_family == AF_INET) {
            uint32_t a=ntohl(((struct sockaddr_in *)p->ai_addr)->sin_addr.s_addr);
            unsigned b=a>>24;
            if (!b || b==10 || b==127 || b>=224 || (a>>16)==0xa9fe || (a>>16)==0xc0a8 ||
                (a>>20)==0xac1 || (a>>22)==0x191) ok=NO;
        } else ok=NO;
    }
    freeaddrinfo(list);
    return ok;
}

@interface DaisyRequest : NSObject <NSURLSessionDataDelegate>
@property(nonatomic,strong) NSMutableData *data;
@property(nonatomic) NSUInteger limit;
@property(nonatomic,copy) void (^done)(NSInteger, NSData *);
@end
@implementation DaisyRequest
- (void)URLSession:(NSURLSession *)s task:(NSURLSessionTask *)t willPerformHTTPRedirection:(NSHTTPURLResponse *)r newRequest:(NSURLRequest *)req completionHandler:(void (^)(NSURLRequest *))completion {
    completion(nil);
}
- (void)URLSession:(NSURLSession *)s dataTask:(NSURLSessionDataTask *)t didReceiveData:(NSData *)chunk {
    NSUInteger n = MIN(chunk.length,self.limit-self.data.length);
    [self.data appendBytes:chunk.bytes length:n];
    if (self.data.length == self.limit) [t cancel];
}
- (void)URLSession:(NSURLSession *)s task:(NSURLSessionTask *)t didCompleteWithError:(NSError *)error {
    NSInteger code = [(NSHTTPURLResponse *)t.response statusCode];
    self.done(error && self.data.length<self.limit ? 0 : code,self.data);
    [s finishTasksAndInvalidate];
}
@end
static void fetch(NSURLRequest *req, NSUInteger limit, void (^done)(NSInteger, NSData *)) {
    DaisyRequest *d=[DaisyRequest new];
    d.data=[NSMutableData data]; d.limit=limit; d.done=done;
    NSURLSessionConfiguration *cfg=NSURLSessionConfiguration.ephemeralSessionConfiguration;
    cfg.HTTPCookieStorage=nil; cfg.URLCredentialStorage=nil; cfg.URLCache=nil;
    cfg.timeoutIntervalForResource=14;
    NSURLSession *s=[NSURLSession sessionWithConfiguration:cfg delegate:d delegateQueue:nil];
    [[s dataTaskWithRequest:req] resume];
}
static NSString *match(NSString *text, NSString *pattern) {
    NSRegularExpression *re=[NSRegularExpression regularExpressionWithPattern:pattern options:NSRegularExpressionCaseInsensitive error:nil];
    NSTextCheckingResult *m=[re firstMatchInString:text options:0 range:NSMakeRange(0,text.length)];
    return m ? [text substringWithRange:[m rangeAtIndex:1]] : @"";
}
static NSString *excerpt(NSString *text, NSString *query) {
    NSString *best=@"";
    NSInteger score=0;
    NSArray *terms=[query componentsSeparatedByString:@" "];
    for(NSString *raw in [text componentsSeparatedByString:@"\n"]) {
        if(raw.length<38 || [raw hasPrefix:@"#"] || [raw hasPrefix:@"!["] || [raw containsString:@"http"]) continue;
        NSString *line=clean(raw);
        if (!best.length) best=line;
        NSArray *parts=[[[NSRegularExpression regularExpressionWithPattern:@"(?<=[.!?])\\s+" options:0 error:nil]
            stringByReplacingMatchesInString:line options:0 range:NSMakeRange(0,line.length) withTemplate:@"\n"] componentsSeparatedByString:@"\n"];
        for (NSString *sentence in parts) {
            if (sentence.length<38 || sentence.length>230 || [sentence containsString:@"..."]) continue;
            NSInteger value=1;
            for(NSString *term in terms)
                if([sentence localizedCaseInsensitiveContainsString:term]) value+=3;
            if([sentence rangeOfCharacterFromSet:NSCharacterSet.decimalDigitCharacterSet].location!=NSNotFound) value+=2;
            if(sentence.length<=150) value+=3;
            if([sentence hasSuffix:@"."]) value+=2;
            if(value>score) { best=sentence; score=value; }
        }
    }
    return clean([best stringByReplacingOccurrencesOfString:@"**" withString:@""]);
}
// Normalize the hosted MCP response and the authenticated Search API to the same fields.
static NSArray *results(NSData *data, BOOL keyed, NSString *query, uint32_t *status) {
    NSString *body=[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    if(!keyed && [body containsString:@"data: "]) {
        for(NSString *line in [body componentsSeparatedByString:@"\n"])
            if([line hasPrefix:@"data: "]) { data=[[line substringFromIndex:6] dataUsingEncoding:NSUTF8StringEncoding]; break; }
    }
    id obj=[NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    if(![obj isKindOfClass:NSDictionary.class]) { *status=502; return @[]; }
    NSMutableArray *out=[NSMutableArray array];
    if (keyed) {
        if (![obj[@"results"] isKindOfClass:NSArray.class]) { *status=502; return @[]; }
        for(id item in obj[@"results"]) {
            if(![item isKindOfClass:NSDictionary.class]) continue;
            NSMutableArray *passages=[NSMutableArray array];
            if([item[@"highlights"] isKindOfClass:NSArray.class])
                for(id h in item[@"highlights"]) [passages addObject:string(h)];
            NSString *image=string(item[@"image"]);
            if (!image.length && [item[@"extras"] isKindOfClass:NSDictionary.class]) {
                id links=item[@"extras"][@"imageLinks"];
                if ([links isKindOfClass:NSArray.class]) for (id candidate in links) {
                    NSString *link=string(candidate);
                    NSString *path=link.lowercaseString;
                    if (![path hasPrefix:@"https://"] || [path containsString:@"logo"] ||
                        [path containsString:@"icon"] || [path containsString:@"avatar"] ||
                        [path containsString:@"sprite"] || [path containsString:@".gif"]) continue;
                    if ([path containsString:@".jpg"] || [path containsString:@".jpeg"] || [path containsString:@".webp"]) {
                        image=link; break;
                    }
                }
            }
            [out addObject:@{@"url":string(item[@"url"]),@"title":clean(string(item[@"title"])),
                @"image":image,@"body":excerpt([passages componentsJoinedByString:@"\n"],query)}];
        }
    } else {
        NSDictionary *result=obj[@"result"];
        if (![result isKindOfClass:NSDictionary.class] || ![result[@"content"] isKindOfClass:NSArray.class]) { *status=502; return @[]; }
        if ([result[@"isError"] isKindOfClass:NSNumber.class] && [result[@"isError"] boolValue]) { *status=[body containsString:@"rate limit"] ? 429 : 502; return @[]; }
        for(id item in result[@"content"]) {
            if(![item isKindOfClass:NSDictionary.class]) continue;
            for(NSString *chunk in [string(item[@"text"]) componentsSeparatedByString:@"Title: "]) {
                NSString *url=match(chunk,@"\\nURL: (https://[^\\s]+)");
                if (!url.length) continue;
                NSString *title=clean([chunk componentsSeparatedByString:@"\n"].firstObject);
                [out addObject:@{@"url":url,@"title":title,@"body":excerpt(chunk,query),@"image":@""}];
            }
        }
    }
    return out;
}
// Load the Swift planner from the signed bundle or next to the development binary.
typedef void (*Planner)(uint32_t, const char *, const char *, typeof(&daisy_deliver));
void daisy_plan(uint32_t kind, const uint8_t *p, size_t n, const uint8_t *prev, size_t prevLen) {
    NSString *text = [[NSString alloc] initWithBytes:p length:n encoding:NSUTF8StringEncoding];
    NSString *last = [[NSString alloc] initWithBytes:prev length:prevLen encoding:NSUTF8StringEncoding];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        static Planner generate;
        static dispatch_once_t once;
        dispatch_once(&once, ^{
            NSBundle *bundle = NSBundle.mainBundle;
            NSString *dir = [bundle.bundlePath.pathExtension isEqual:@"app"] ? bundle.privateFrameworksPath :
                bundle.executablePath.stringByDeletingLastPathComponent;
            void *handle = dlopen([dir stringByAppendingPathComponent:@"Discovery.dylib"].fileSystemRepresentation, RTLD_NOW | RTLD_LOCAL);
            if (handle) generate = (Planner)dlsym(handle, "daisy_generate");
        });
        if (generate && text && last) generate(kind, text.UTF8String, last.UTF8String, daisy_deliver);
        else daisy_deliver(kind, 503, NULL, 0);
    });
}

void daisy_search(uint32_t kind, const uint8_t *p, size_t n, uint32_t keyed) {
    NSString *query=[[NSString alloc] initWithBytes:p length:n encoding:NSUTF8StringEncoding];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0), ^{
        NSString *key=keyed ? (sessionKey() ?: exaKey()) : nil;
        if(keyed && !key.length) { daisy_deliver(kind,401,NULL,0); return; }
        NSURL *url=[NSURL URLWithString:keyed ? @"https://api.exa.ai/search" : @"https://mcp.exa.ai/mcp"];
        NSMutableURLRequest *req=[NSMutableURLRequest requestWithURL:url];
        req.HTTPMethod=@"POST";
        [req setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
        if(keyed) [req setValue:key forHTTPHeaderField:@"x-api-key"];
        else [req setValue:@"application/json, text/event-stream" forHTTPHeaderField:@"Accept"];
        NSString *objective = @"Find original, relevant sources addressing the intent of the search. Prefer firsthand accounts and useful illustrations.";
        NSDictionary *payload=keyed ? @{@"query":query,@"numResults":@8,@"contents":@{@"highlights":@YES,@"extras":@{@"imageLinks":@4}}} :
            @{@"jsonrpc":@"2.0",@"id":@1,@"method":@"tools/call",@"params":@{@"name":@"web_search_exa",@"arguments":@{
             @"query":query,@"objective":objective,@"numResults":@8}}};
        req.HTTPBody=[NSJSONSerialization dataWithJSONObject:payload options:0 error:nil];
        fetch(req,2000000,^(NSInteger code,NSData *d){
            uint32_t status=(uint32_t)code;
            NSArray *items=status==200 ? results(d,keyed,query,&status) : @[];
            NSData *reply=[NSJSONSerialization dataWithJSONObject:items options:0 error:nil];
            daisy_deliver(kind,status,reply.bytes,reply.length);
        });
    });
}

// Crop once off the UI thread. The app uploads only a small fixed-size RGBA texture.
static void thumbnail(uint32_t kind, NSURL *u) {
    if (!publicSite(u)) return;
    fetch([NSURLRequest requestWithURL:u],5000000,^(NSInteger code,NSData *d){
        if(code!=200 || d.length>=5000000) return;
        CGImageSourceRef src=CGImageSourceCreateWithData((__bridge CFDataRef)d,NULL);
        if(!src) return;
        NSDictionary *opts=@{(id)kCGImageSourceCreateThumbnailFromImageAlways:@YES,
            (id)kCGImageSourceCreateThumbnailWithTransform:@YES,(id)kCGImageSourceThumbnailMaxPixelSize:@900};
        CGImageRef image=CGImageSourceCreateThumbnailAtIndex(src,0,(__bridge CFDictionaryRef)opts);
        CFRelease(src);
        if(!image) return;
        CGFloat w=CGImageGetWidth(image),h=CGImageGetHeight(image);
        if(w>=180 && h>=90) {
            CGFloat scale=MAX(536/w,260/h);
            NSMutableData *pixels=[NSMutableData dataWithLength:536*260*4];
            CGColorSpaceRef cs=CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
            CGContextRef c=CGBitmapContextCreate(pixels.mutableBytes,536,260,8,536*4,cs,(CGBitmapInfo)kCGImageAlphaPremultipliedLast);
            CGColorSpaceRelease(cs);
            if(c) {
                CGPathRef rounded=CGPathCreateWithRoundedRect(CGRectMake(0,0,536,260),24,24,NULL);
                CGContextAddPath(c,rounded);
                CGContextClip(c);
                CGPathRelease(rounded);
                CGContextDrawImage(c,CGRectMake((536-w*scale)/2,(260-h*scale)/2,w*scale,h*scale),image);
                CGContextRelease(c);
                daisy_deliver(kind,200,pixels.bytes,pixels.length);
            }
        }
        CGImageRelease(image);
    });
}
void daisy_preview(uint32_t kind,const uint8_t *p,size_t n,const uint8_t *img,size_t m) {
    NSURL *page=[NSURL URLWithString:[[NSString alloc] initWithBytes:p length:n encoding:NSUTF8StringEncoding]];
    NSString *image=[[NSString alloc] initWithBytes:img length:m encoding:NSUTF8StringEncoding];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0), ^{
        if(image.length) { thumbnail(kind,[NSURL URLWithString:image]); return; }
        if(!publicSite(page)) return;
        fetch([NSURLRequest requestWithURL:page],240000,^(NSInteger code,NSData *d){
            if(code!=200) return;
            NSString *html=[[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding] ?: [[NSString alloc] initWithData:d encoding:NSISOLatin1StringEncoding];
            NSString *tag=match(html,@"(<meta\\s[^>]{0,1200}(?:og:image|twitter:image)['\"][^>]{0,1200}>)");
            NSString *src=match(tag,@"content\\s*=\\s*['\"]([^'\"<>]+)");
            if(src.length) thumbnail(kind,[NSURL URLWithString:[src stringByReplacingOccurrencesOfString:@"&amp;" withString:@"&"] relativeToURL:page].absoluteURL);
        });
    });
}
