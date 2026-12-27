import QtQuick
import Quickshell

// Base of every service: work (polls, processes, Pipewire binds) runs only while something holds
// a reference. Use ServiceRef in a widget, or addRef()/removeRef() in pairs.
// A service whose parts cost more runs them one by one: it lists them in `moduleRefs` ({ cpu: 0,
// gpu: 0 }) and in `defaultModules` the ones a reference without `modules` holds;
// `moduleRefs.<name> > 0` says whether one is held.
Singleton {
    property int refCount: 0
    readonly property bool active: refCount > 0
    property var moduleRefs: ({})
    property var defaultModules: []

    function addRef(modules) {
        refCount++;
        bump(modules, 1);
    }
    function removeRef(modules) {
        refCount = Math.max(0, refCount - 1);
        bump(modules, -1);
    }
    function bump(modules, by) {
        const m = Object.assign({}, moduleRefs);
        for (const k of (modules ?? defaultModules))
            if (k in m)
                m[k] = Math.max(0, m[k] + by);
        moduleRefs = m;
    }
}
