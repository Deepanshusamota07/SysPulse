#define _POSIX_C_SOURCE 200809L
#include <stdio.h>
#include <sys/statvfs.h>
#include <sys/utsname.h>

int main(void)
{
    struct utsname host;
    struct statvfs disk;
    if (uname(&host) || statvfs("/", &disk)) {
        perror("probe");
        return 1;
    }
    printf("host=%s kernel=%s arch=%s\n", host.nodename, host.release, host.machine);
    printf("root_available_mib=%.0Lf\n",
           (long double)disk.f_bavail * disk.f_frsize / 1048576);
    return fflush(stdout) || ferror(stdout);
}
