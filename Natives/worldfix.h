#pragma once
// Copies a region file for a world of one's own and marks the chunks in it as finished where the mod Bobby did not.
// How many needed that, or -1 when the file could not be read or written
int crystall_world_region(const char *from, const char *to);
