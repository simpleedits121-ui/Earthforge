#pragma once
#include <cstdint>
namespace efe {
struct EngineConfig { std::uint32_t fixed_tick_hz{60}; };
class Engine final {
public:
 bool initialize(const EngineConfig& config = {});
 void tick(double delta_seconds);
 void shutdown();
 [[nodiscard]] bool is_initialized() const noexcept { return initialized_; }
 [[nodiscard]] std::uint64_t frame_count() const noexcept { return frame_count_; }
private: EngineConfig config_{}; bool initialized_{false}; std::uint64_t frame_count_{0};
};
}