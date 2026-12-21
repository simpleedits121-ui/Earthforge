#include "efe/world/world.hpp"
#include <functional>
namespace efe::world {
std::size_t VoxelCoordHash::operator()(const VoxelCoord& p) const noexcept { std::size_t h=std::hash<std::int32_t>{}(p.x); h^=std::hash<std::int32_t>{}(p.y)+0x9e3779b9u+(h<<6u)+(h>>2u); h^=std::hash<std::int32_t>{}(p.z)+0x9e3779b9u+(h<<6u)+(h>>2u); return h; }
void EditableVolume::set(VoxelCoord p,MaterialId m) { if(m==0) edits_.erase(p); else edits_.insert_or_assign(p,m); }
MaterialId EditableVolume::get(VoxelCoord p) const noexcept { auto it=edits_.find(p); return it==edits_.end()?MaterialId{0}:it->second; }
}