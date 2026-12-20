# wmzz — WCPulseReplica compiler

`wmzz` is the Linux CI/build repository. Source of truth and releases live in private `4501870-netizen/wcb`, under `WCPulseReplica/`.

## Configure source access
Create a GitHub fine-grained PAT restricted to **only `4501870-netizen/wcb`**, with **Contents: Read-only**. In `wmzz` → Settings → Secrets and variables → Actions, add it as `WCB_READ_TOKEN`.

No credential is committed to this repository. The workflow fails early when the secret is missing.

## Build
Open Actions → **Build WCPulse Replica** → Run workflow. `wcb_ref` defaults to `main`. The Ubuntu runner fetches private source, sets up Theos + the pinned iPhoneOS 16.5 SDK, builds an arm64 rootless dylib and `iphoneos-arm64e` package metadata, then uploads a 30-day artifact to the workflow run.

## Publish into wcb
Publishing is opt-in. To enable it, create another fine-grained token restricted to only `wcb`, with **Contents: Read and write**, and add it to `wmzz` Actions secrets as `WCB_RELEASE_TOKEN`. Select `publish_to_wcb=true` when manually running the workflow. It creates a release in the private source repo and attaches the deb, dylib, and injection plist. Keep the read-only and release credentials separate.

## Important
This is an experimental toolbar replica. A successful CI build is not proof that WeChat 8.0.80 displays the toolbar or that private action selectors work. Current device reports no installed copy; hook attachment and runtime UI still need verification.
