#include <errno.h>
#include <fcntl.h>
#include <stdio.h>

int main(int argc, char **argv)
{
    if (argc != 3) {
        fputs("usage: install-app staged-app destination\n", stderr);
        return 2;
    }

    // Both bundles are on the same volume. Concurrent installations can swap
    // complete bundles, and interruption cannot leave the destination missing.
    if (renameatx_np(AT_FDCWD, argv[1], AT_FDCWD, argv[2], RENAME_SWAP) == 0) {
        return 0;
    }
    if (errno == ENOENT) {
        if (renameatx_np(AT_FDCWD, argv[1], AT_FDCWD, argv[2], RENAME_EXCL) == 0) {
            return 0;
        }
        if (errno == EEXIST &&
            renameatx_np(AT_FDCWD, argv[1], AT_FDCWD, argv[2], RENAME_SWAP) == 0) {
            return 0;
        }
    }
    perror("Could not install application");
    return 1;
}
