#include <stdio.h>
#include <stdlib.h>

#include "chdb.h"

int main(void) {
#ifdef CHDB_VERSION_NUMBER
    printf("%d\n", CHDB_VERSION_NUMBER);
    return EXIT_SUCCESS;
#endif

/* Added in 26.7.0 */
#ifndef CHDB_VERSION
    fprintf(stderr, "CHDB_VERSION not defined\n");
    return EXIT_FAILURE;
#endif

    int major = 0, minor = 0, patch = 0;
    if (sscanf(CHDB_VERSION, "%d.%d.%d", &major, &minor, &patch) != 3) {
        fprintf(stderr, "Cannot parse version from \"%s\"\n", CHDB_VERSION);
        return EXIT_FAILURE;
    }

    printf("%d\n", major * 10000 + minor * 100 + patch);
    return EXIT_SUCCESS;
}
