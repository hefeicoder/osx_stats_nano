// Compile against the host SDK. Only the sampler loads this library.
#include <libproc.h>
#include <mach/mach_time.h>
#include <errno.h>

// CPU counters use Mach ticks (not nanoseconds on Apple silicon).
int usage(int pid, double *out) {
    // Older kernels and some virtual Macs only expose the original counters.
#if defined(RUSAGE_INFO_V6)
    struct rusage_info_v6 r = {0};
    int status = proc_pid_rusage(pid, RUSAGE_INFO_V6, (rusage_info_t *)&r);
    if (status && errno == EINVAL)
        status = proc_pid_rusage(pid, RUSAGE_INFO_V4, (rusage_info_t *)&r);
    if (status) return errno;
    out[8] = r.ri_energy_nj;
#else
    struct rusage_info_v4 r;
    if (proc_pid_rusage(pid, RUSAGE_INFO_V4, (rusage_info_t *)&r)) return errno;
    out[8] = 0;
#endif
    mach_timebase_info_data_t tb;
    if (mach_timebase_info(&tb) != KERN_SUCCESS) return EINVAL;

    out[0] = r.ri_proc_start_abstime;
    out[1] = r.ri_phys_footprint / 1048576.0;
    out[2] = r.ri_resident_size / 1048576.0;
    out[3] = r.ri_lifetime_max_phys_footprint / 1048576.0;
    out[4] = (r.ri_user_time + r.ri_system_time) * (double)tb.numer / tb.denom / 1e9;
    out[5] = r.ri_interrupt_wkups;
    out[6] = r.ri_pkg_idle_wkups;
    out[7] = r.ri_diskio_byteswritten;
    return 0;
}
