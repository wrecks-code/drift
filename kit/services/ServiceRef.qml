import QtQuick

// Holds a service while `active`: `ServiceRef { service: Weather; active: root.visible }`.
// `modules` goes to services that start parts separately (SystemLoad: ["cpu", "memory", "gpu"]).
// A service is a singleton, so it runs once per process however many widgets (one per bar)
// hold it; it stops when the last reference goes.
QtObject {
    property var service: null
    property bool active: true
    property var modules: undefined

    // Change handlers fire while the object is still being built, before `held` gets its initial
    // value (which would then wipe what they did): nothing is held until it is complete.
    property bool built: false
    property var held
    property var heldModules

    function sync() {
        if (!built)
            return;
        const want = active && service ? service : null;
        if (want === (held ?? null) && JSON.stringify(modules) === JSON.stringify(heldModules))
            return;
        if (held)
            held.removeRef(heldModules);
        held = want;
        heldModules = modules;
        if (want)
            want.addRef(modules);
    }

    onServiceChanged: sync()
    onActiveChanged: sync()
    onModulesChanged: sync()
    Component.onCompleted: {
        built = true;
        sync();
    }
    Component.onDestruction: if (held)
        held.removeRef(heldModules)
}
