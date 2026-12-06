#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// A float32, int64 or bool tensor: raw little-endian bytes plus shape.
@interface HVTensor : NSObject
@property (nonatomic, readonly) NSData *data;
@property (nonatomic, readonly) NSArray<NSNumber *> *shape;
@property (nonatomic, readonly) BOOL isInt64;
@property (nonatomic, readonly) BOOL isBool;
+ (instancetype)floats:(NSData *)data shape:(NSArray<NSNumber *> *)shape;
+ (instancetype)int64s:(NSData *)data shape:(NSArray<NSNumber *> *)shape;
/// one byte per element (0 / 1)
+ (instancetype)bools:(NSData *)data shape:(NSArray<NSNumber *> *)shape;
@end

/// A model's running state (a KV-cache and the like), kept inside ONNX Runtime between runs: a step's state outputs
/// become the next step's inputs without being copied out (Pocket TTS's state is ~50 MB, at ~100 steps a second).
@interface HVOnnxState : NSObject
/// the starting values, by the model's input names (copied in)
- (instancetype)initWithTensors:(NSDictionary<NSString *, HVTensor *> *)tensors;
/// a separate copy (a voice's conditioned state, reused for every sentence)
- (HVOnnxState *)duplicate;
@end

/// One ONNX Runtime session (onnxruntime 1.31.1, Microsoft's iOS build from NuGet). With `gpu`, the graph runs
/// through Core ML restricted to CPU+GPU (no Neural Engine); nodes Core ML can't take stay on ORT's CPU provider.
@interface HVOnnxSession : NSObject
/// format: "MLProgram" or "NeuralNetwork" (Core ML on CPU+GPU), nil: ORT's CPU provider only.
- (nullable instancetype)initWithPath:(NSString *)path
                               format:(nullable NSString *)format
                             cacheDir:(nullable NSString *)cacheDir
                                error:(NSError **)error;
/// threads: ORT's intra-op threads (0: its default); inter-op stays 1. CPU provider only.
- (nullable instancetype)initWithPath:(NSString *)path threads:(int)threads error:(NSError **)error;
- (nullable NSDictionary<NSString *, HVTensor *> *)run:(NSDictionary<NSString *, HVTensor *> *)inputs
                                               outputs:(NSArray<NSString *> *)outputs
                                                 error:(NSError **)error;
/// Runs with a state: every value in `state` goes in under its input name; each output named in `stateOutputs`
/// (output name -> input name) replaces that input's value in `state`. Returns the other `outputs`.
- (nullable NSDictionary<NSString *, HVTensor *> *)run:(NSDictionary<NSString *, HVTensor *> *)inputs
                                                 state:(HVOnnxState *)state
                                          stateOutputs:(NSDictionary<NSString *, NSString *> *)stateOutputs
                                               outputs:(NSArray<NSString *> *)outputs
                                                 error:(NSError **)error;
@end

NS_ASSUME_NONNULL_END
