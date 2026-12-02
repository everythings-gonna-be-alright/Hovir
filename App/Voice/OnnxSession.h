#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// A float32 or int64 tensor: raw little-endian bytes plus shape.
@interface HVTensor : NSObject
@property (nonatomic, readonly) NSData *data;
@property (nonatomic, readonly) NSArray<NSNumber *> *shape;
@property (nonatomic, readonly) BOOL isInt64;
+ (instancetype)floats:(NSData *)data shape:(NSArray<NSNumber *> *)shape;
+ (instancetype)int64s:(NSData *)data shape:(NSArray<NSNumber *> *)shape;
@end

/// One ONNX Runtime session (onnxruntime 1.31.1, Microsoft's iOS build from NuGet). With `gpu`, the graph runs
/// through Core ML restricted to CPU+GPU (no Neural Engine); nodes Core ML can't take stay on ORT's CPU provider.
@interface HVOnnxSession : NSObject
/// format: "MLProgram" or "NeuralNetwork" (Core ML on CPU+GPU), nil: ORT's CPU provider only.
- (nullable instancetype)initWithPath:(NSString *)path
                               format:(nullable NSString *)format
                             cacheDir:(nullable NSString *)cacheDir
                                error:(NSError **)error;
- (nullable NSDictionary<NSString *, HVTensor *> *)run:(NSDictionary<NSString *, HVTensor *> *)inputs
                                               outputs:(NSArray<NSString *> *)outputs
                                                 error:(NSError **)error;
@end

NS_ASSUME_NONNULL_END
