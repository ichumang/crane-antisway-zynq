/* test_main.c */
#include "check.h"

unsigned g_checks = 0u;
unsigned g_failed = 0u;

int main(void)
{
    test_fx();
    test_crane_io();
    test_proto();
    printf("firmware unit tests: %u checks, %u failed\n", g_checks, g_failed);
    return (g_failed == 0u) ? 0 : 1;
}
