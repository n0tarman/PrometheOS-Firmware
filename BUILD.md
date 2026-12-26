# Building with build.sh

`build.sh` builds the Xenium flash images and the PrometheOS Tools (PromTools) XBE from WSL. Visual Studio 2003 is not needed: it uses the VC7.1 compiler and XDK libraries that come with the classic RXDK.

## Quick start

From the repo root, in WSL:

```bash
./build.sh            # build both
./build.sh xenium     # Xenium flash images only
./build.sh tools      # PromTools only
```

A full build takes a few minutes.

## Dependencies

| Dependency | Notes |
|---|---|
| WSL with bash | Only standard tools are used (`grep`, `sed`, `cut`, `xargs`, `wslpath`) |
| Classic RXDK | Must contain `bin/vc71`, `bin/imagebld.exe`, `include` and `lib`. Default location: `C:\Program Files (x86)\RXDK\xbox` |
| .NET SDK for Windows, 6.0 or newer | Builds the packer. The Linux SDK does not work with this script |
| .NET 6 runtime for Windows | Runs the packer. Included in the 6.0 SDK, but not in newer ones |
| Internet access | First run only, to download the packer's NuGet packages |
| `Input/prometheos-xenium.bin` | Xenium images only. See below |

The clang-based [RXDK-SDK](https://github.com/Team-Resurgent/RXDK-SDK) does not work here. It has no VC7.1 compiler, and the source does not currently compile with clang.

Keep the repo on a Windows drive (for example `/mnt/d/...`), not in the Linux home folder. Some `#include` lines do not match the case of the real filenames, which can break the build on a case-sensitive filesystem.

### Input/prometheos-xenium.bin

This is an existing 2MB PrometheOS Xenium image. The bootloader is copied from it into the new images. Git ignores the file, so you have to add it yourself after cloning.

## Output

Finished files go to `PrometheOSUtility/Build/`, replacing any with the same names:

| File | Use |
|---|---|
| `prometheos-xenium.bin` | 2MB image, for flashing from PrometheOS or PromTools |
| `prometheos-xenium-4mb.bin` | 4MB image for the 4MB OpenXenium, for an external programmer. The 2MB image is in the upper half and the lower half is blank |
| `prometheos-tools.xbe` | PromTools, to run on the Xbox |

The unpackaged XBEs and the object files and compiler logs (`obj/`) are in `PrometheOSXbe/PrometheOSXbe/Release-Xenium/` and `Release-Tools/`.

Have a way to recover the modchip (an external programmer or a second modchip) before flashing a new build.

## Settings

Set these as environment variables:

| Variable | Default | Purpose |
|---|---|---|
| `JOBS` | `8` | Number of files compiled at once |
| `RXDK` | `/mnt/c/Program Files (x86)/RXDK/xbox` | RXDK `xbox` folder |
| `DOTNET` | `/mnt/c/Program Files/dotnet/dotnet.exe` | Windows `dotnet.exe` |

```bash
JOBS=4 RXDK="/mnt/d/RXDK/xbox" ./build.sh xenium
```

## What it does

1. Reads the source file list from `PrometheOSXbe.vcproj` and compiles every file with flags matching the project's Release configurations. Xenium is built with the `XENIUM` define and PromTools with `TOOLS`. Every run is a full rebuild.
2. Links with the XDK libraries and converts the result to an XBE with `imagebld`.
3. Builds `PrometheOSPacker` and runs it with `--package-only` to produce the output files.

New source files only need to be added to `PrometheOSXbe.vcproj`. Compiler flags and libraries are set by `CFLAGS` and `LIBS` in `build.sh`.

## Changing the web UI

`build.sh` does not re-embed the web files. After changing them, run this before building:

```bash
cd PrometheOSUtility/PrometheOSPacker
"/mnt/c/Program Files/dotnet/dotnet.exe" run -c Release -- --minify-only
```

If you changed the IP address in the web `.js` files, set `prometheosWebTestIp` in the packer's `Program.cs` to match first.

## Troubleshooting

| Message | Meaning |
|---|---|
| `not found: ...` | The RXDK or `dotnet.exe` is not in the default location. Set `RXDK` or `DOTNET` |
| `Input/prometheos-xenium.bin is missing` | Add the file described above |
| `FAILED: <file>` | That file did not compile. The full log is in `obj/` under the `Release-` folder |
| `warning IM1038: cannot open map file` | Harmless. No debug map is generated |
| `DllNotFoundException` when running the packer yourself | LZXToolkit 1.0.2 is missing its native library. `build.sh` uses 1.0.1 for its own build without changing `PrometheOSPacker.csproj` |
| `Exec format error` when running a `.exe` yourself | WSL's Windows interop is not registered. `build.sh` works around this. For other commands, run `/init <exe> <exe> <arguments>` (the path is given twice) |
