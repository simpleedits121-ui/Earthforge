#pragma once
#include <cstddef>
#include <cstdint>
#include <unordered_map>
namespace efe::world {
struct VoxelCoord { std::int32_t x{},y{},z{}; friend bool operator==(const VoxelCoord&,const VoxelCoord&)=default; };
struct VoxelCoordHash { std::size_t operator()(const VoxelCoord&) const noexcept; };
using MaterialId=std::uint16_t;
// Prototype edit overrides only; not yet chunked density/SDF terrain.
class EditableVolume final {
public: void set(VoxelCoord,MaterialId); [[nodiscard]] MaterialId get(VoxelCoord) const noexcept; [[nodiscard]] std::size_t modified_voxel_count() const noexcept { return edits_.size(); } void clear() noexcept { edits_.clear(); }
private: std::unordered_map<VoxelCoord,MaterialId,VoxelCoordHash> edits_;
};
}