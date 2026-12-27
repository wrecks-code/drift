import QtQuick
import Quickshell
import "parts/wifi"

// Headless test: the Wi-Fi page's QR code (parts/wifi: QrEncode, ShareCode). The text reaches
// the encoder on stdin, never on its command line; without qrencode there is no code and no
// error, the password still shows; with qrencode (deps.json) a real code comes out.
// `drift test wifiprompt` runs it.
ShellRoot {
    Item {
        id: t

        TestRun {
            id: run
        }
        function check(name, ok, info) {
            run.check(name, ok, info);
        }
        function all(o, pred, out) {
            if (!o)
                return out;
            if (pred(o))
                out.push(o);
            for (const c of (o.children || []))
                all(c, pred, out);
            return out;
        }

        width: 400
        height: 600

        // Stands in for qrencode: a 2×2 code, only when the text came in on stdin.
        QrEncode {
            id: fake
            check: ["true"]
            command: ["sh", "-c", "x=$(cat); [ \"$x\" = \"WIFI:T:WPA;S:Home;P:secret;;\" ] && printf '##  \\n  ##\\n'"]
        }
        // No qrencode on this machine.
        QrEncode {
            id: missing
            check: ["sh", "-c", "exit 1"]
            command: ["sh", "-c", "echo ran >&2; printf '##\\n'"]
        }
        // The real one, when installed.
        QrEncode {
            id: real
        }
        Shot {
            id: shot
        }
        ShareCode {
            id: code
            width: 400
            password: "secret"
        }

        // Each step waits for what it checks: the encoders done, not a fixed time.
        Component.onCompleted: run.steps([() => {
                fake.text = "WIFI:T:WPA;S:Home;P:secret;;";
                missing.text = "WIFI:T:WPA;S:Home;P:secret;;";
                real.text = "WIFI:T:nopass;S:Test;;";
                code.text = "WIFI:T:nopass;S:Test;;";
            }, [() => fake.matrix.length > 0 && missing.checked && real.checked && (!real.available || real.matrix.length > 0 && code.matrix.length > 0), () => {
                t.check("the text goes in on stdin, the code comes out", JSON.stringify(fake.matrix) === JSON.stringify([[true, false], [false, true]]), JSON.stringify(fake.matrix));
                t.check("no qrencode: no code, not tried", !missing.available && missing.checked && missing.matrix.length === 0);
                const qr = t.all(code, o => o.objectName === "wifiQr", [])[0];
                const pw = t.all(code, o => o.objectName === "wifiPassword", [])[0];
                t.check("the password shows under the code", pw.visible && pw.text === "secret");
                if (real.available) {
                    const n = real.matrix.length;
                    t.check("qrencode: a square code of 21 modules or more", n >= 21 && n % 2 === 1 && real.matrix.every(r => r.length === n), n);
                    t.check("the code shows", qr.visible && code.matrix.length >= 21);
                    // A picture of it (DRIFT_SHOT).
                    shot.take(code, "wifi-qr");
                } else {
                    console.log("DRIFT-TEST NOTE qrencode is not installed: the real code is not checked");
                    t.check("without qrencode no code shows", !qr.visible);
                }
            }], [() => shot.idle(), () => {
                // Only the picture's time (DRIFT_SHOT): the check below is on what this step sets.
                code.text = "";
                t.check("no text, no code", code.matrix.length === 0 && !t.all(code, o => o.objectName === "wifiQr", [])[0].visible);
            }]])
    }
}
