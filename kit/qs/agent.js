.pragma library

// Drift's address and the name it gives in every request it makes (docs/NETWORK.md; MET Norway's
// terms ask for a way to reach whoever asks). No version and nothing about the machine. The Python
// side has the same two in bin/drift_lib/helpers.py.
var PROJECT_URL = "https://github.com/wrecks-code/drift";
var USER_AGENT = "Drift (+" + PROJECT_URL + ")";

// A GET request opened under that name; the caller sets onreadystatechange and sends it.
function get(xhr, url) {
    xhr.open("GET", url);
    xhr.setRequestHeader("User-Agent", USER_AGENT);
    return xhr;
}
