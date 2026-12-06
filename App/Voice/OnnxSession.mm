#import "OnnxSession.h"
#import <onnxruntime/onnxruntime_cxx_api.h>
#include <memory>
#include <string>
#include <unordered_map>
#include <vector>

@implementation HVTensor
- (instancetype)initWith:(NSData *)data shape:(NSArray<NSNumber *> *)shape int64:(BOOL)int64 boolean:(BOOL)boolean {
    if ((self = [super init])) { _data = data; _shape = shape; _isInt64 = int64; _isBool = boolean; }
    return self;
}
+ (instancetype)floats:(NSData *)data shape:(NSArray<NSNumber *> *)shape { return [[self alloc] initWith:data shape:shape int64:NO boolean:NO]; }
+ (instancetype)int64s:(NSData *)data shape:(NSArray<NSNumber *> *)shape { return [[self alloc] initWith:data shape:shape int64:YES boolean:NO]; }
+ (instancetype)bools:(NSData *)data shape:(NSArray<NSNumber *> *)shape { return [[self alloc] initWith:data shape:shape int64:NO boolean:YES]; }
@end

static ONNXTensorElementDataType elementType(HVTensor *t) {
    return t.isInt64 ? ONNX_TENSOR_ELEMENT_DATA_TYPE_INT64 : t.isBool ? ONNX_TENSOR_ELEMENT_DATA_TYPE_BOOL
                                                           : ONNX_TENSOR_ELEMENT_DATA_TYPE_FLOAT;
}

static size_t elementSize(ONNXTensorElementDataType type) {
    switch (type) {
        case ONNX_TENSOR_ELEMENT_DATA_TYPE_INT64: return 8;
        case ONNX_TENSOR_ELEMENT_DATA_TYPE_BOOL: return 1;
        default: return 4;
    }
}

/// an empty tensor's data (NSData has no bytes for it; ORT wants a pointer all the same)
static float emptyData[1] = {0};
static void *bytesOf(HVTensor *t) { return t.data.length ? const_cast<void *>(t.data.bytes) : emptyData; }

static std::vector<int64_t> shapeOf(HVTensor *t) {
    std::vector<int64_t> shape;
    for (NSNumber *d in t.shape) shape.push_back(d.longLongValue);
    return shape;
}

/// A tensor ORT owns, with these bytes copied in (or another value's).
static Ort::Value ownedTensor(const std::vector<int64_t> &shape, ONNXTensorElementDataType type, const void *bytes, size_t length) {
    Ort::AllocatorWithDefaultOptions allocator;
    Ort::Value v = Ort::Value::CreateTensor(allocator, shape.data(), shape.size(), type);
    if (length > 0) memcpy(v.GetTensorMutableRawData(), bytes, length);
    return v;
}

static HVTensor *tensorFrom(Ort::Value &value) {
    auto info = value.GetTensorTypeAndShapeInfo();
    NSMutableArray *shape = [NSMutableArray array];
    for (auto d : info.GetShape()) [shape addObject:@(d)];
    size_t n = info.GetElementCount();
    auto type = info.GetElementType();
    NSData *data = [NSData dataWithBytes:value.GetTensorRawData() length:n * elementSize(type)];
    switch (type) {
        case ONNX_TENSOR_ELEMENT_DATA_TYPE_INT64: return [HVTensor int64s:data shape:shape];
        case ONNX_TENSOR_ELEMENT_DATA_TYPE_BOOL: return [HVTensor bools:data shape:shape];
        default: return [HVTensor floats:data shape:shape];
    }
}

@implementation HVOnnxState {
@public
    std::unordered_map<std::string, Ort::Value> _values;
}

- (instancetype)initWithTensors:(NSDictionary<NSString *, HVTensor *> *)tensors {
    if ((self = [super init])) {
        for (NSString *name in tensors) {
            HVTensor *t = tensors[name];
            _values.emplace(name.UTF8String, ownedTensor(shapeOf(t), elementType(t), t.data.bytes, t.data.length));
        }
    }
    return self;
}

- (HVOnnxState *)duplicate {
    HVOnnxState *copy = [[HVOnnxState alloc] init];
    for (auto &[name, value] : _values) {
        auto info = value.GetTensorTypeAndShapeInfo();
        auto type = info.GetElementType();
        copy->_values.emplace(name, ownedTensor(info.GetShape(), type, value.GetTensorRawData(),
                                                info.GetElementCount() * elementSize(type)));
    }
    return copy;
}
@end

static Ort::Env &sharedEnv() {
    static Ort::Env env = [] {
        // read when the environment is built (DisableTelemetryEvents alone came too late: the 1DS client had
        // already connected to Microsoft)
#if DEBUG
        if (!getenv("HOVIR_ORT_TELEMETRY_AB"))  // A/B check only: lets the telemetry through to prove the fix
#endif
        setenv("ORT_DISABLE_TELEMETRY", "1", 1);
        Ort::Env e(ORT_LOGGING_LEVEL_WARNING, "hovir");
        // Microsoft's ONNX Runtime build ships 1DS telemetry that reports to mobile.events.data.microsoft.com.
        // Hovir sends nothing anywhere: switched off before any session is created.
        e.DisableTelemetryEvents();
        return e;
    }();
    return env;
}

static NSError *errorFrom(const std::exception &e) {
    return [NSError errorWithDomain:@"onnxruntime" code:1
                           userInfo:@{NSLocalizedDescriptionKey: [NSString stringWithUTF8String:e.what()]}];
}

@implementation HVOnnxSession {
    std::unique_ptr<Ort::Session> _session;
}

- (nullable instancetype)initWithPath:(NSString *)path format:(NSString *)format cacheDir:(NSString *)cacheDir error:(NSError **)error {
    if (!(self = [super init])) return nil;
    try {
        Ort::SessionOptions options;
        options.SetGraphOptimizationLevel(GraphOptimizationLevel::ORT_ENABLE_ALL);
        if (format) {
            std::unordered_map<std::string, std::string> coreml = {
                {"MLComputeUnits", "CPUAndGPU"},  // the GPU; never the Neural Engine
                {"ModelFormat", format.UTF8String},
                {"AllowLowPrecisionAccumulationOnGPU", "1"},
            };
            if (cacheDir) coreml["ModelCacheDirectory"] = cacheDir.UTF8String;  // compiled once, not every launch
            options.AppendExecutionProvider("CoreML", coreml);
        }
        _session = std::make_unique<Ort::Session>(sharedEnv(), path.fileSystemRepresentation, options);
    } catch (const std::exception &e) {
        if (error) *error = errorFrom(e);
        return nil;
    }
    return self;
}

- (nullable instancetype)initWithPath:(NSString *)path threads:(int)threads error:(NSError **)error {
    if (!(self = [super init])) return nil;
    try {
        Ort::SessionOptions options;
        options.SetGraphOptimizationLevel(GraphOptimizationLevel::ORT_ENABLE_ALL);
        if (threads > 0) options.SetIntraOpNumThreads(threads);
        options.SetInterOpNumThreads(1);
        _session = std::make_unique<Ort::Session>(sharedEnv(), path.fileSystemRepresentation, options);
    } catch (const std::exception &e) {
        if (error) *error = errorFrom(e);
        return nil;
    }
    return self;
}

- (nullable NSDictionary<NSString *, HVTensor *> *)run:(NSDictionary<NSString *, HVTensor *> *)inputs
                                                 state:(HVOnnxState *)state
                                          stateOutputs:(NSDictionary<NSString *, NSString *> *)stateOutputs
                                               outputs:(NSArray<NSString *> *)outputs
                                                 error:(NSError **)error {
    try {
        auto memory = Ort::MemoryInfo::CreateCpu(OrtArenaAllocator, OrtMemTypeDefault);
        std::vector<std::string> inNames, outNames;
        std::vector<Ort::Value> inValues;
        std::vector<std::vector<int64_t>> shapes;
        shapes.reserve(inputs.count);
        for (NSString *name in inputs) {
            HVTensor *t = inputs[name];
            shapes.push_back(shapeOf(t));
            inNames.emplace_back(name.UTF8String);
            // borrowed: ORT only reads inputs
            inValues.push_back(Ort::Value::CreateTensor(memory, bytesOf(t), t.data.length,
                                                        shapes.back().data(), shapes.back().size(), elementType(t)));
        }
        std::vector<const char *> inPtrs;
        for (auto &n : inNames) inPtrs.push_back(n.c_str());
        // the state goes in as it is (its values are passed, not copied)
        std::vector<OrtValue *> raw;
        for (auto &v : inValues) raw.push_back(v);
        for (auto &[name, value] : state->_values) { inPtrs.push_back(name.c_str()); raw.push_back(value); }
        std::vector<std::string> wanted;
        for (NSString *name in outputs) wanted.emplace_back(name.UTF8String);
        std::vector<std::string> stateIn;
        for (NSString *out in stateOutputs) { wanted.emplace_back(out.UTF8String); stateIn.emplace_back(stateOutputs[out].UTF8String); }
        std::vector<const char *> outPtrs;
        for (auto &n : wanted) outPtrs.push_back(n.c_str());
        std::vector<Ort::Value> results;
        for (size_t i = 0; i < wanted.size(); i++) results.emplace_back(nullptr);
        _session->Run(Ort::RunOptions{nullptr}, inPtrs.data(), reinterpret_cast<const Ort::Value *>(raw.data()), raw.size(),
                      outPtrs.data(), results.data(), results.size());
        NSMutableDictionary *out = [NSMutableDictionary dictionary];
        for (size_t i = 0; i < outputs.count; i++) out[outputs[i]] = tensorFrom(results[i]);
        // the new state replaces the old (moved, not copied)
        for (size_t k = 0; k < stateIn.size(); k++) {
            state->_values.erase(stateIn[k]);
            state->_values.emplace(stateIn[k], std::move(results[outputs.count + k]));
        }
        return out;
    } catch (const std::exception &e) {
        if (error) *error = errorFrom(e);
        return nil;
    }
}

- (nullable NSDictionary<NSString *, HVTensor *> *)run:(NSDictionary<NSString *, HVTensor *> *)inputs
                                               outputs:(NSArray<NSString *> *)outputs
                                                 error:(NSError **)error {
    try {
        auto memory = Ort::MemoryInfo::CreateCpu(OrtArenaAllocator, OrtMemTypeDefault);
        std::vector<std::string> inNames, outNames;
        std::vector<Ort::Value> inValues;
        std::vector<std::vector<int64_t>> shapes;
        inNames.reserve(inputs.count); shapes.reserve(inputs.count);
        for (NSString *name in inputs) {
            HVTensor *t = inputs[name];
            std::vector<int64_t> shape;
            for (NSNumber *d in t.shape) shape.push_back(d.longLongValue);
            shapes.push_back(shape);
            inNames.emplace_back(name.UTF8String);
            void *bytes = bytesOf(t);  // ORT only reads inputs
            inValues.push_back(Ort::Value::CreateTensor(memory, bytes, t.data.length, shapes.back().data(),
                                                        shapes.back().size(), elementType(t)));
        }
        for (NSString *name in outputs) outNames.emplace_back(name.UTF8String);
        std::vector<const char *> inPtrs, outPtrs;
        for (auto &n : inNames) inPtrs.push_back(n.c_str());
        for (auto &n : outNames) outPtrs.push_back(n.c_str());

        auto results = _session->Run(Ort::RunOptions{nullptr}, inPtrs.data(), inValues.data(), inValues.size(),
                                     outPtrs.data(), outPtrs.size());
        NSMutableDictionary *out = [NSMutableDictionary dictionary];
        for (size_t i = 0; i < results.size(); i++) out[outputs[i]] = tensorFrom(results[i]);
        return out;
    } catch (const std::exception &e) {
        if (error) *error = errorFrom(e);
        return nil;
    }
}
@end
