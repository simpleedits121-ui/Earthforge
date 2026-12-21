#pragma once
#include <cstdint>
#include <string_view>
namespace efe::addons {
inline constexpr std::uint32_t kAddonApiVersion=1;
struct AddonManifest { std::string_view id; std::string_view version; std::uint32_t required_api{kAddonApiVersion}; bool trusted_native_code{false}; };
class IAddon { public: virtual ~IAddon()=default; [[nodiscard]] virtual const AddonManifest& manifest() const noexcept=0; virtual bool on_load()=0; virtual void on_unload() noexcept=0; };
// Contract only: loading, permissions and sandboxing are not implemented.
}