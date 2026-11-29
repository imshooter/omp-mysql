#include "argon2.h"
#include "core.h"

#if defined(_MSC_VER)
#include <intrin.h>
#else
#include <cpuid.h>
#endif

void fill_segment_sse2(const argon2_instance_t *instance, argon2_position_t position);
void fill_segment_avx2(const argon2_instance_t *instance, argon2_position_t position);

static int avx2Usable(void) {
#if defined(_MSC_VER)
	int info[4];
	__cpuid(info, 0);
	if (info[0] < 7) {
		return 0;
	}
	__cpuid(info, 1);
	if ((info[2] & (1 << 27)) == 0 || (info[2] & (1 << 28)) == 0 || (_xgetbv(0) & 6) != 6) {
		return 0;
	}
	__cpuidex(info, 7, 0);
	return (info[1] & (1 << 5)) != 0;
#else
	unsigned a, b, c, d, low, high;
	if (__get_cpuid_max(0, 0) < 7) {
		return 0;
	}
	__cpuid(1, a, b, c, d);
	if ((c & (1u << 27)) == 0 || (c & (1u << 28)) == 0) {
		return 0;
	}
	__asm__ volatile("xgetbv" : "=a"(low), "=d"(high) : "c"(0));
	if ((low & 6) != 6) {
		return 0;
	}
	__cpuid_count(7, 0, a, b, c, d);
	return (b & (1u << 5)) != 0;
#endif
}

void fill_segment(const argon2_instance_t *instance, argon2_position_t position) {
	static volatile int avx2 = -1;
	if (avx2 < 0) {
		avx2 = avx2Usable();
	}
	if (avx2) {
		fill_segment_avx2(instance, position);
	} else {
		fill_segment_sse2(instance, position);
	}
}
