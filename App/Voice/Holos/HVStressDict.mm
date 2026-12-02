#import "HVStressDict.h"
#include <marisa.h>
#include <memory>
#include <string>

@implementation HVStressDict {
    std::unique_ptr<marisa::Trie> _trie;
}

- (nullable instancetype)initWithPath:(NSString *)path error:(NSError **)error {
    if (!(self = [super init])) return nil;
    try {
        _trie = std::make_unique<marisa::Trie>();
        _trie->mmap(path.fileSystemRepresentation);  // 12 MB, paged in on demand
    } catch (const std::exception &e) {
        if (error) *error = [NSError errorWithDomain:@"HVStressDict" code:1
                                            userInfo:@{NSLocalizedDescriptionKey: @(e.what())}];
        return nil;
    }
    return self;
}

/// Python marisa_trie.BytesTrie stores "word" + 0xFF + value as keys: a predictive search for word + 0xFF
/// finds the entry, and what follows the separator is the value.
- (nullable NSData *)valueFor:(NSString *)word {
    std::string query(word.UTF8String);
    query.push_back('\xff');
    marisa::Agent agent;
    agent.set_query(query.data(), query.size());
    if (!_trie->predictive_search(agent)) return nil;
    const char *key = agent.key().ptr();
    size_t length = agent.key().length();
    return [NSData dataWithBytes:key + query.size() length:length - query.size()];
}
@end
