// Runs the two models that are built into this library, with the ONNX Runtime that Dart found. It isn't
// linked to that, because each system puts libraries somewhere else.
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

#include "onnxruntime_c_api.h"

#if defined(__APPLE__)
#define SECTION ".section __TEXT,__const\n"
#define NAME(name) "_" name
#define BACK ".text\n"
#else
#define SECTION ".pushsection .rodata\n"
#define NAME(name) name
#define BACK ".popsection\n"
#endif
// clang-format off
#define MODEL(name, path)                        \
  __asm__(SECTION ".balign 16\n"                 \
          ".globl " NAME(#name) "\n"             \
          NAME(#name) ":\n.incbin \"" path "\"\n" \
          ".globl " NAME(#name "_end") "\n"      \
          NAME(#name "_end") ":\n.byte 0\n" BACK); \
  extern const unsigned char name[] __attribute__((visibility("hidden"))), \
      name##_end[] __attribute__((visibility("hidden")))
// clang-format on
MODEL(picture_text_find, FIND_MODEL);
MODEL(picture_text_read, READ_MODEL);

#define SHOWN __attribute__((visibility("default")))

typedef struct {
  const OrtApi *api;
  OrtEnv *env;
  OrtSession *find, *read;
  OrtMemoryInfo *memory;
  char *letters;
} Reader;

/// Whether something went wrong.
static int failed(const OrtApi *api, OrtStatus *status) {
  if (status == NULL) return 0;
  api->ReleaseStatus(status);
  return 1;
}

SHOWN void picture_text_close(Reader *reader) {
  if (reader == NULL) return;
  const OrtApi *api = reader->api;
  if (reader->memory) api->ReleaseMemoryInfo(reader->memory);
  if (reader->read) api->ReleaseSession(reader->read);
  if (reader->find) api->ReleaseSession(reader->find);
  if (reader->env) api->ReleaseEnv(reader->env);
  free(reader->letters);
  free(reader);
}

/// The letters that the second model knows, one on each line, as it says itself.
static char *letters_of(const OrtApi *api, const OrtSession *session) {
  OrtModelMetadata *about = NULL;
  OrtAllocator *allocator = NULL;
  char *found = NULL, *copy = NULL;
  if (failed(api, api->GetAllocatorWithDefaultOptions(&allocator))) return NULL;
  if (failed(api, api->SessionGetModelMetadata(session, &about))) return NULL;
  if (!failed(api, api->ModelMetadataLookupCustomMetadataMap(about, allocator, "character", &found)) &&
      found != NULL) {
    size_t length = strlen(found) + 1;
    copy = malloc(length);
    if (copy) memcpy(copy, found, length);
    (void)failed(api, api->AllocatorFree(allocator, found));
  }
  api->ReleaseModelMetadata(about);
  return copy;
}

/// Null if the runtime can't be used here.
SHOWN Reader *picture_text_open(const OrtApiBase *base, int threads) {
  const OrtApi *api = base->GetApi(ORT_API_VERSION);
  if (api == NULL) return NULL;
  Reader *reader = calloc(1, sizeof(Reader));
  if (reader == NULL) return NULL;
  reader->api = api;
  OrtSessionOptions *options = NULL;
  int bad = failed(api, api->CreateEnv(ORT_LOGGING_LEVEL_FATAL, "picture_text", &reader->env)) ||
            // It never sends anything on the systems the app is for. This says so in any case.
            failed(api, api->DisableTelemetryEvents(reader->env)) ||
            failed(api, api->CreateSessionOptions(&options)) ||
            failed(api, api->SetIntraOpNumThreads(options, threads)) ||
            // Each line has another width, so memory kept for one is of no use for the next.
            failed(api, api->DisableCpuMemArena(options)) ||
            failed(api, api->DisableMemPattern(options)) ||
            failed(api, api->CreateSessionFromArray(
                            reader->env, picture_text_find,
                            (size_t)(picture_text_find_end - picture_text_find), options,
                            &reader->find)) ||
            failed(api, api->CreateSessionFromArray(
                            reader->env, picture_text_read,
                            (size_t)(picture_text_read_end - picture_text_read), options,
                            &reader->read)) ||
            failed(api, api->CreateCpuMemoryInfo(OrtArenaAllocator, OrtMemTypeDefault,
                                                 &reader->memory)) ||
            (reader->letters = letters_of(api, reader->read)) == NULL;
  if (options) api->ReleaseSessionOptions(options);
  if (bad) {
    picture_text_close(reader);
    return NULL;
  }
  return reader;
}

SHOWN const char *picture_text_letters(const Reader *reader) { return reader->letters; }

static OrtValue *run(Reader *reader, OrtSession *session, float *pixels, int64_t height,
                     int64_t width) {
  const OrtApi *api = reader->api;
  const int64_t shape[] = {1, 3, height, width};
  const char *in = "x", *out = "fetch_name_0";
  OrtValue *input = NULL, *output = NULL;
  if (!failed(api, api->CreateTensorWithDataAsOrtValue(
                       reader->memory, pixels, (size_t)(3 * height * width) * sizeof(float), shape,
                       4, ONNX_TENSOR_ELEMENT_DATA_TYPE_FLOAT, &input)) &&
      failed(api, api->Run(session, NULL, &in, (const OrtValue *const *)&input, 1, &out, 1,
                           &output))) {
    output = NULL;
  }
  if (input) api->ReleaseValue(input);
  return output;
}

/// How many numbers [value] has. The last ones of its shape are put in [last].
static size_t size_of(const OrtApi *api, const OrtValue *value, int64_t *last) {
  OrtTensorTypeAndShapeInfo *info = NULL;
  size_t count = 0, sides = 0;
  int64_t shape[8];
  if (failed(api, api->GetTensorTypeAndShape(value, &info))) return 0;
  if (failed(api, api->GetTensorShapeElementCount(info, &count)) ||
      failed(api, api->GetDimensionsCount(info, &sides)) || sides < 1 || sides > 8 ||
      failed(api, api->GetDimensions(info, shape, sides))) {
    count = 0;
  } else {
    *last = shape[sides - 1];
  }
  api->ReleaseTensorTypeAndShapeInfo(info);
  return count;
}

/// How likely each pixel is part of a line of text. Returns 0 if it can't say.
SHOWN int picture_text_find_lines(Reader *reader, float *pixels, int height, int width,
                                  float *likely) {
  const OrtApi *api = reader->api;
  OrtValue *output = run(reader, reader->find, pixels, height, width);
  if (output == NULL) return 0;
  float *found = NULL;
  int64_t last = 0;
  size_t count = (size_t)height * (size_t)width;
  int good = size_of(api, output, &last) == count && last == width &&
             !failed(api, api->GetTensorMutableData(output, (void **)&found));
  if (good) memcpy(likely, found, count * sizeof(float));
  api->ReleaseValue(output);
  return good;
}

/// The likeliest letter at each step along a line, and how likely it is. Returns how many steps there
/// are, at most [most], or 0 if it can't say.
SHOWN int picture_text_read_line(Reader *reader, float *pixels, int height, int width, int most,
                                 int32_t *letters, float *likely) {
  const OrtApi *api = reader->api;
  OrtValue *output = run(reader, reader->read, pixels, height, width);
  if (output == NULL) return 0;
  float *found = NULL;
  int64_t each = 0;
  size_t count = size_of(api, output, &each);
  int steps = 0;
  if (count > 0 && each > 0 && !failed(api, api->GetTensorMutableData(output, (void **)&found))) {
    steps = (int)(count / (size_t)each);
    if (steps > most) steps = most;
    for (int step = 0; step < steps; step++) {
      const float *one = found + (size_t)step * (size_t)each;
      int best = 0;
      for (int i = 1; i < each; i++) {
        if (one[i] > one[best]) best = i;
      }
      letters[step] = best;
      likely[step] = one[best];
    }
  }
  api->ReleaseValue(output);
  return steps;
}
