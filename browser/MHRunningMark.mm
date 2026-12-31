#import "MHRunningMark.h"

#include <fcntl.h>
#include <limits.h>
#include <signal.h>
#include <sys/stat.h>
#include <unistd.h>

namespace {

char markPath[PATH_MAX];
time_t installationTime;

time_t installationTimeOfProgram()
{
    struct stat program;
    NSString* path = [[NSBundle mainBundle] executablePath];
    return path && stat([path fileSystemRepresentation], &program) == 0 ? program.st_ctime : 0;
}

BOOL isMarkOfThisInstallation()
{
    const int file = open(markPath, O_RDONLY | O_CLOEXEC);
    if (file < 0)
        return NO;
    time_t written = 0;
    const ssize_t length = read(file, &written, sizeof(written));
    close(file);
    return length == sizeof(written) && written == installationTime;
}

void removeMarkAndTerminate(int signal)
{
    unlink(markPath);
    raise(signal);
}

}

@implementation MHRunningMark

+ (BOOL)startAtPath:(NSString*)path
{
    if (![path getFileSystemRepresentation:markPath maxLength:sizeof(markPath)]) {
        markPath[0] = 0;
        return NO;
    }
    installationTime = installationTimeOfProgram();
    const BOOL interrupted = isMarkOfThisInstallation();
    [self place];
    struct sigaction action = {};
    action.sa_handler = &removeMarkAndTerminate;
    action.sa_flags = SA_RESETHAND;
    sigemptyset(&action.sa_mask);
    sigaction(SIGTERM, &action, nullptr);
    return interrupted;
}

+ (void)place
{
    const int file = open(markPath, O_CREAT | O_WRONLY | O_TRUNC | O_CLOEXEC, S_IRUSR | S_IWUSR);
    if (file < 0)
        return;
    if (write(file, &installationTime, sizeof(installationTime)) != static_cast<ssize_t>(sizeof(installationTime)))
        unlink(markPath);
    close(file);
}

+ (void)remove
{
    unlink(markPath);
}

@end
