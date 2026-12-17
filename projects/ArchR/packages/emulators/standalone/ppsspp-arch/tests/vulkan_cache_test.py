#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Host test. Pass a clean, pinned PPSSPP source directory, not the build tree."""
from pathlib import Path
import os
import shutil
import subprocess
import sys
import tempfile

tests = Path(__file__).resolve().parent
src = Path(sys.argv[1]).resolve()
device = tests.parent / "patches/RK3326"
with tempfile.TemporaryDirectory() as tmp:
    root = Path(tmp)
    vk = root / "GPU/Vulkan"
    vk.mkdir(parents=True)
    for name in ("GPU_Vulkan.cpp", "ShaderManagerVulkan.cpp", "PipelineManagerVulkan.cpp"):
        shutil.copy(src / "GPU/Vulkan" / name, vk)
    shader = vk / "ShaderManagerVulkan.cpp"
    assert "#define CACHE_VERSION 69\n" in shader.read_text(), "expected v2.0 cache format"
    for patch in sorted(device.glob("*.patch")):
        subprocess.run(["patch", "--batch", "--fuzz=0", "-p1", "-i", patch], cwd=root, check=True)
    assert "#define CACHE_VERSION 1070" in shader.read_text(), "RK3326 needs the driver cache format"
    gpu = (vk / "GPU_Vulkan.cpp").read_text()
    assert "SavePipelineCache(f, true," in gpu and "LoadPipelineCache(f, true," in gpu

    # Compile the production branches, including the outer checksum and deletion
    # path. Only shader compilation, the pipeline list and Vulkan calls are fakes.
    def extract(name, text, start, end=None):
        pos = text.index(start)
        stop = text.index(end, pos) if end else len(text)
        (root / (name + ".inc")).write_text(text[pos:stop])

    pm = (vk / "PipelineManagerVulkan.cpp").read_text()
    extract("header", pm, "static const uint32_t A36_RAW_CACHE_MAGIC", "using namespace PPSSPP_VK")
    extract("write", pm, "if (saveRawPipelineCache)", "int64_t seekPosOnFailure")
    extract("read", pm, "if (loadRawPipelineCache)", "// Read the number of pipelines.")
    extract("version", shader.read_text(), "#define CACHE_HEADER_MAGIC", "bool ShaderManagerVulkan::LoadCache(FILE")
    extract("checksum", (src / "GPU/Common/ShaderCommon.cpp").read_text(), "bool AppendShaderCacheChecksum")
    extract("load", gpu, "void GPU_Vulkan::LoadCache(", "void GPU_Vulkan::SaveCache(")
    subprocess.run([os.getenv("CXX", "c++"), "-std=c++17", "-O1", "-g", "-fsanitize=address,undefined",
                    "-fno-sanitize-recover=all", "-I", root, "-I", src, "-I", src / "ext/vulkan",
                    tests / "vulkan_cache_test.cpp", "-o", root / "test"], check=True)
    subprocess.run([root / "test"], cwd=root, check=True)
