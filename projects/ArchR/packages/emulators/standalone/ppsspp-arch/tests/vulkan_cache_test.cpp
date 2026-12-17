// SPDX-License-Identifier: GPL-2.0-or-later
// Built by vulkan_cache_test.py. No GPU or console needed.
#include <algorithm>
#include <cassert>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <filesystem>
#include <fstream>
#include <memory>
#include <string>
#define VK_NO_PROTOTYPES
#include "ext/vulkan/vulkan_core.h"
#define XXH_INLINE_ALL
#include "ext/xxhash.h"
#define WARN_LOG(...)
#define INFO_LOG(...)
#define NOTICE_LOG(...)
#define _dbg_assert_ assert
#include "header.inc"

using Path = std::filesystem::path;
namespace File {
auto Ftell = ftell;
auto Fseek = fseek;
FILE *OpenCFile(const Path &name, const char *mode) { return fopen(name.c_str(), mode); }
void Delete(const Path &name) { assert(std::filesystem::remove(name)); }
bool ReadBinaryFileToString(const Path &name, std::string *data) {
	std::ifstream in(name, std::ios::binary);
	if (!in) return false;
	data->resize(std::filesystem::file_size(name));
	return bool(in.read(data->data(), data->size()));
}
}
#include "checksum.inc"

struct DrawEngineVulkan { int GetPipelineLayout() { return 0; } };
struct ShaderManagerVulkan {
	static bool LoadCacheFlags(FILE *, DrawEngineVulkan *);
	bool LoadCache(FILE *f);
};
#include "version.inc"
bool ShaderManagerVulkan::LoadCache(FILE *f) { return !fseek(f, sizeof(VulkanCacheHeader), SEEK_SET); }

struct Device {
	VkPhysicalDeviceProperties properties{};
	Device &GetPhysicalDeviceProperties() { return *this; }
	VkDevice GetDevice() { return VK_NULL_HANDLE; }
} device;
auto &props = device.properties;
const auto handle = reinterpret_cast<VkPipelineCache>(1);
const Path path = "game.vkshadercache";
constexpr size_t limit = 64 * 1024 * 1024;
static_assert(A36_RAW_CACHE_MAX == limit);
size_t reported, returned, submitted;
int reads, lists, merges, destroys;
bool reject;
VkResult vkGetPipelineCacheData(VkDevice, VkPipelineCache, size_t *size, void *buffer) {
	if (!buffer) {
		*size = reported;
		return VK_SUCCESS;
	}
	++reads;
	assert(*size == reported && *size <= limit);
	VkPipelineCacheHeaderVersionOne vk{sizeof(vk), VK_PIPELINE_CACHE_HEADER_VERSION_ONE, props.vendorID, props.deviceID};
	memcpy(vk.pipelineCacheUUID, props.pipelineCacheUUID, VK_UUID_SIZE);
	memcpy(buffer, &vk, sizeof(vk));
	*size = returned;
	return VK_SUCCESS;
}
VkResult vkCreatePipelineCache(VkDevice, const VkPipelineCacheCreateInfo *pc, void *, VkPipelineCache *cache) {
	if (pc->pInitialData) {
		submitted = pc->initialDataSize;
		if (reject) return VK_ERROR_INITIALIZATION_FAILED;
	}
	*cache = handle;
	return VK_SUCCESS;
}
void vkMergePipelineCaches(VkDevice, VkPipelineCache, int, VkPipelineCache *) { ++merges; }
void vkDestroyPipelineCache(VkDevice, VkPipelineCache, void *) { ++destroys; }

struct Pipelines {
	Device *vulkan_ = &device;
	VkPipelineCache pipelineCache_ = handle;
	void save(FILE *file, bool saveRawPipelineCache) {
		size_t dataSize = 0;
		#include "write.inc"
		// A marker in place of the pipeline list catches a misaligned fallback.
		fputs("LIST", file);
	}
	bool LoadPipelineCache(FILE *file, bool loadRawPipelineCache, ShaderManagerVulkan *, bool, int, int) {
		#include "read.inc"
		char marker[4];
		if (fread(marker, 1, 4, file) != 4 || memcmp(marker, "LIST", 4)) return false;
		++lists;
		return true;
	}
} pipelines;
struct { bool bShaderCache = true; } g_Config;
struct { void SetUseFlags(int) {} } gstate_c;
struct GPU_Vulkan {
	bool draw_ = true;
	DrawEngineVulkan drawEngine_;
	ShaderManagerVulkan shader;
	ShaderManagerVulkan *shaderManagerVulkan_ = &shader;
	Pipelines *pipelineManager_ = &pipelines;
	int msaaLevel_ = 0;
	int CheckGPUFeatures() { return 0; }
	void LoadCache(const Path &);
} gpu;
#include "load.inc"

constexpr size_t header = sizeof(VulkanCacheHeader);
constexpr size_t raw = header + sizeof(A36RawCacheHeader);
void save(size_t bytes = 64, size_t actual = 0) {
	reported = bytes;
	returned = actual ? actual : bytes;
	reads = 0;
	FILE *file = File::OpenCFile(path, "wb");
	VulkanCacheHeader h{CACHE_HEADER_MAGIC, CACHE_VERSION};
	assert(file && fwrite(&h, sizeof(h), 1, file) == 1);
	pipelines.pipelineCache_ = handle;
	pipelines.save(file, true);
	assert(!fclose(file) && AppendShaderCacheChecksum(path));
}
void load(size_t bytes, bool keep = true, bool existing = false) {
	submitted = lists = merges = destroys = 0;
	pipelines.pipelineCache_ = existing ? handle : VK_NULL_HANDLE;
	gpu.LoadCache(path);
	assert(submitted == bytes && lists == int(keep));
	assert(std::filesystem::exists(path) == keep);
	assert(merges == destroys && merges == int(existing && bytes && !reject));
	if (keep) assert(pipelines.pipelineCache_);
}
void change(size_t offset, uint32_t value, bool repair = true) {
	FILE *f = File::OpenCFile(path, "r+b");
	assert(f && !fseek(f, offset, SEEK_SET) && fwrite(&value, sizeof(value), 1, f) == 1 && !fclose(f));
	if (repair) {
		std::filesystem::resize_file(path, std::filesystem::file_size(path) - sizeof(uint64_t));
		assert(AppendShaderCacheChecksum(path));
	}
}

int main() {
	props.vendorID = 0x13b5;
	props.deviceID = 0x7093;
	props.driverVersion = 1;
	props.pipelineCacheUUID[0] = 1;
	const auto mali = props;
	auto pan = mali;
	pan.driverVersion = 2;
	pan.pipelineCacheUUID[0] = 2;
	save();
	load(64);
	load(64, true, true);
	reject = true;
	load(64);
	reject = false;
	for (auto field : {&VkPhysicalDeviceProperties::vendorID, &VkPhysicalDeviceProperties::deviceID,
	                   &VkPhysicalDeviceProperties::driverVersion}) {
		props.*field ^= 1;
		load(0);
		props = mali;
	}
	props.pipelineCacheUUID[15] ^= 1;
	load(0);
	props = pan;
	load(0);
	save();
	load(64);
	props = mali;
	load(0);
	puts("ok driver switch in both directions, individual IDs, UUID, merge and driver rejection");

	save();
	change(offsetof(VulkanCacheHeader, version), 69);
	load(0, false);
	save();
	load(64);
	load(64);
	puts("ok old version deleted, replacement reused twice");

	save();
	change(raw + 40, 123, false);
	load(0, false);
	save();
	std::filesystem::resize_file(path, raw + 15);
	load(0, false);
	for (size_t cut : {header + 1, raw + 1}) {
		save();
		std::filesystem::resize_file(path, cut);
		assert(AppendShaderCacheChecksum(path));
		load(0, false);
	}
	save();
	change(header, 0);
	load(0, false);
	save();
	change(raw + 40, 123);
	load(0);
	for (size_t offset : {0, 4, 8, 12, 16}) {
		save();
		change(raw + offset, 0xffffffff);
		std::string data;
		assert(File::ReadBinaryFileToString(path, &data));
		uint64_t hash = XXH3_64bits(data.data() + raw, 64);
		change(header + offsetof(A36RawCacheHeader, hash), uint32_t(hash));
		change(header + offsetof(A36RawCacheHeader, hash) + 4, uint32_t(hash >> 32));
		load(0);
	}
	puts("ok outer checksum, truncation, inner hash and Vulkan header");

	save(limit);
	assert(reads == 1);
	load(limit);
	save(limit + 1);
	assert(reads == 0);
	load(0);
	change(header + offsetof(A36RawCacheHeader, size), limit + 1);
	load(0, false);
	save(8);
	assert(reads == 0);
	load(0);
	save(64, limit + 1);
	load(0);
	puts("ok 64 MiB accepted, oversize and invalid driver sizes rejected");
}
