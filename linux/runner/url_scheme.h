#ifndef RUNNER_URL_SCHEME_H_
#define RUNNER_URL_SCHEME_H_

// Only the deb installs a desktop entry for mornye://, so the browser cannot
// hand an extension callback back to a zip or AppImage copy. Points the
// per-user handler at this copy unless the current one already starts it,
// and removes the entries that earlier launches left behind.
void register_url_scheme();

#endif  // RUNNER_URL_SCHEME_H_
