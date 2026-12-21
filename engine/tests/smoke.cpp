#include "efe/core/engine.hpp"
#include "efe/world/world.hpp"
#include <cassert>
int main(){ efe::Engine e; assert(e.initialize()); e.tick(1.0/60.0); assert(e.frame_count()==1); e.shutdown(); assert(!e.is_initialized()); efe::world::EditableVolume v; efe::world::VoxelCoord p{2,-1,7}; assert(v.get(p)==0); v.set(p,3); assert(v.get(p)==3); assert(v.modified_voxel_count()==1); v.set(p,0); assert(v.get(p)==0); assert(v.modified_voxel_count()==0); }