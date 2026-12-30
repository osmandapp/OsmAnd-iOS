// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <cmath>
#include <string>
#include <algorithm>
namespace permis_a_plus {
struct Estimate { int kmh = 0; bool cautious = false; };
inline int explicitKmh(const std::string& value) {
    if (value.empty()) return 0;
    std::string v = value;
    if (v.size() > 5 && v.substr(v.size()-5) == " km/h") v.resize(v.size()-5);
    if (v.empty() || v.size()>3) return 0;
    int n = 0;
    for (char c : v) { if (c<'0'||c>'9') return 0; n=n*10+c-'0'; }
    return n>=5 && n<=130 ? n : 0;
}
inline Estimate estimate(int posted, const std::string& highway, const std::string& divided) {
    if (posted<5 || posted>130 || highway.empty()) return {};
    if (highway == "motorway") return {std::min(posted, posted==130?110:100),false};
    if (divided == "yes") return {std::min(posted,100),false};
    return {std::min(posted,80),divided != "no" && posted>80};
}
struct AlertGate {
    int previousLimit = 0;
    double lastAlert = -1;
    void reset() { previousLimit=0; lastAlert=-1; }
    bool update(double speedKmh, int limit, double now) {
        if (!std::isfinite(speedKmh) || speedKmh<0 || limit<5 || limit>130 || !std::isfinite(now) || now<0) { reset(); return false; }
        if (previousLimit != limit) { previousLimit=limit; lastAlert=-1; }
        if (speedKmh<=limit) { if (speedKmh<=limit-1) lastAlert=-1; return false; }
        if (lastAlert>=0 && now-lastAlert<30) return false;
        lastAlert=now; return true;
    }
};
}
