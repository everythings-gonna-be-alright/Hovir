#import "OnnxSession.h"
#import <onnxruntime/onnxruntime_cxx_api.h>
#include <memory>
#include <string>
#include <unordered_map>
#include <vector>

@implementation HVTensor
- (instancetype)initWith:(NSData *)data shape:(NSArray<NSNumber *> *)shape int64:(BOOL)int64 {
    if ((self = [super init])) { _data = data; _shape = shape; _isInt64 = int64; }
    return self;
}
+ (instancetype)floats:(NSData *)data shape:(NSArray<NSNumber *> *)shape { return [[self alloc] initWith:data shape:shape int64:NO]; }
+ (instancetype)int64s:(NSData *)data shape:(NSArray<NSNumber *> *)shape { return [[self alloc] initWith:data shape:shape int64:YES]; }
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
            void *bytes = const_cast<void *>(t.data.bytes);  // ORT only reads inputs
            if (t.isInt64) {
                inValues.push_back(Ort::Value::CreateTensor<int64_t>(memory, (int64_t *)bytes, t.data.length / 8,
                                                                     shapes.back().data(), shapes.back().size()));
            } else {
                inValues.push_back(Ort::Value::CreateTensor<float>(memory, (float *)bytes, t.data.length / 4,
                                                                   shapes.back().data(), shapes.back().size()));
            }
        }
        for (NSString *name in outputs) outNames.emplace_back(name.UTF8String);
        std::vector<const char *> inPtrs, outPtrs;
        for (auto &n : inNames) inPtrs.push_back(n.c_str());
        for (auto &n : outNames) outPtrs.push_back(n.c_str());

        auto results = _session->Run(Ort::RunOptions{nullptr}, inPtrs.data(), inValues.data(), inValues.size(),
                                     outPtrs.data(), outPtrs.size());
        NSMutableDictionary *out = [NSMutableDictionary dictionary];
        for (size_t i = 0; i < results.size(); i++) {
            auto info = results[i].GetTensorTypeAndShapeInfo();
            NSMutableArray *shape = [NSMutableArray array];
            for (auto d : info.GetShape()) [shape addObject:@(d)];
            size_t n = info.GetElementCount();
            if (info.GetElementType() == ONNX_TENSOR_ELEMENT_DATA_TYPE_INT64) {
                out[outputs[i]] = [HVTensor int64s:[NSData dataWithBytes:results[i].GetTensorData<int64_t>() length:n * 8] shape:shape];
            } else {
                out[outputs[i]] = [HVTensor floats:[NSData dataWithBytes:results[i].GetTensorData<float>() length:n * 4] shape:shape];
            }
        }
        return out;
    } catch (const std::exception &e) {
        if (error) *error = errorFrom(e);
        return nil;
    }
}
@end
