// SPDX-License-Identifier: GPL-3.0-or-later
#include "../../Sources/Router/PermisAPlusRules.hpp"
#include <cassert>
#include <iostream>
using namespace permis_a_plus;
int main() {
    assert(explicitKmh("130")==130);
    assert(explicitKmh("90 km/h")==90);
    assert(explicitKmh("none")==0);
    assert(explicitKmh("FR:urban")==0);
    assert(explicitKmh("90;80")==0);
    assert(explicitKmh("140")==0);
    assert(explicitKmh("-1")==0);
    assert(estimate(130,"motorway","").kmh==110);
    assert(estimate(110,"motorway","").kmh==100);
    assert(estimate(90,"motorway","").kmh==90);
    assert(estimate(110,"trunk","yes").kmh==100);
    assert(estimate(90,"primary","no").kmh==80);
    assert(estimate(90,"trunk","").cautious);
    assert(estimate(90,"trunk","").kmh==80);
    assert(estimate(50,"residential","").kmh==50);
    assert(!estimate(50,"residential","").cautious);
    assert(estimate(0,"motorway","").kmh==0);
    assert(estimate(90,"","").kmh==0);
    AlertGate g;
    assert(!g.update(110,110,0));
    assert(g.update(110.01,110,1));
    assert(!g.update(112,110,2));
    assert(g.update(112,110,31));
    assert(!g.update(109,110,32));
    assert(g.update(110.01,110,33));
    assert(g.update(90,80,34));
    assert(!g.update(90,0,35));
    assert(g.update(90,80,36));
    assert(!g.update(NAN,80,37));
    std::cout << "28 assertions passed\n";
}
