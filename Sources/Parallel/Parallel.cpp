#include "Parallel.h"

// OpenCascade's own setting for all its booleans, off unless asked. OCCTSwift doesn't pass it on, nor OpenCascade's
// headers, so the one function needed is declared here
class BOPAlgo_Options {
public:
    static void SetParallelMode(bool on);
};

void useAllCores(void) { BOPAlgo_Options::SetParallelMode(true); }
