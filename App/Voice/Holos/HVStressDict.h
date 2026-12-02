#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// The Ukrainian stress dictionary of ukrainian-word-stress (a marisa-trie BytesTrie file, memory-mapped):
/// word -> its packed value (accent positions, and grammar tags where the stress depends on them).
@interface HVStressDict : NSObject
- (nullable instancetype)initWithPath:(NSString *)path error:(NSError **)error;
/// The raw value bytes for an exact word, or nil when it isn't in the dictionary.
- (nullable NSData *)valueFor:(NSString *)word;
@end

NS_ASSUME_NONNULL_END
