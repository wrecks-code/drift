import QtQuick
import Quickshell
import "../services"

// App name and icon for an app id (the `apps` kit widgets take in the Drift bar; the notification
// icons): the app-id substitutions (driftServices), then the desktop entry AppLookup finds, its icon
// from the icon theme.
QtObject {
    // driftServices.appIdSubstitutions ({ type: exact | contains | regex, pattern, replacement }).
    property var substitutions: ServiceSettings.appIdSubstitutions
    // pattern -> its RegExp, or null for one that does not compile (skipped, warned once).
    property var compiled: ({})

    function regex(pattern) {
        if (!(pattern in compiled)) {
            try {
                compiled[pattern] = new RegExp(pattern);
            } catch (e) {
                compiled[pattern] = null;
                console.warn("driftServices.appIdSubstitutions: skipped the regex " + JSON.stringify(pattern) + ": " + e.message);
            }
        }
        return compiled[pattern];
    }

    function replaced(appId) {
        for (const sub of substitutions ?? []) {
            if ((sub.type === "exact" && appId === sub.pattern) || (sub.type === "contains" && appId.includes(sub.pattern)))
                return sub.replacement;
            const re = sub.type === "regex" ? regex(String(sub.pattern)) : null;
            const m = re ? appId.match(re) : null;
            if (m)
                return String(sub.replacement).replace(/\$(\d+)/g, (_, n) => m[n] || "");
        }
        return appId.replace(/^steam_app_(\d+)$/, "steam_icon_$1");
    }

    function app(appId) {
        if (!appId)
            return { name: "", icon: "" };
        const id = replaced(appId);
        const entry = AppLookup.resolveEntry(id, "", 0);
        const own = id !== appId ? IconFiles.path(id) : "";
        return {
            name: entry?.name || appId,
            icon: own || IconFiles.path(entry?.icon || id)
        };
    }
}
