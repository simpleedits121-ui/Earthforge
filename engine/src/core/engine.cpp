#include "efe/core/engine.hpp"
#include <cmath>
namespace efe {
bool Engine::initialize(const EngineConfig& config) { if(initialized_ || config.fixed_tick_hz==0) return false; config_=config; frame_count_=0; initialized_=true; return true; }
void Engine::tick(double dt) { if(!initialized_ || !std::isfinite(dt) || dt<0.0) return; ++frame_count_; }
void Engine::shutdown() { initialized_=false; }
}