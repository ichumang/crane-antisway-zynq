/* check.h - small test harness. Each check names the requirement it
 * verifies; tools/trace.py reads the log. */
#ifndef CHECK_H
#define CHECK_H

#include <stdio.h>

extern unsigned g_checks;
extern unsigned g_failed;

#define CHECK(req, cond)                                                         \
    do {                                                                         \
        g_checks++;                                                              \
        if (cond) {                                                              \
            printf("PASS %s %s:%d\n", (req), __FILE__, __LINE__);                \
        } else {                                                                 \
            g_failed++;                                                          \
            printf("FAIL %s %s:%d %s\n", (req), __FILE__, __LINE__, #cond);      \
        }                                                                        \
    } while (0)

#include "suites.h"

#endif /* CHECK_H */
