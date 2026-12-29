# The online playground, a trial

Studio in the browser, with nothing to install: a page with one example, the cube. **Edit the cube** starts a small Linux
machine for that visitor on [Vercel Sandbox](https://vercel.com/docs/sandbox/concepts), with all of Studio on it, so
the model and the code both change each other as they do on your own computer.

- `Dockerfile` makes the machine: Swift, Studio, and the cube already compiled
- `start.sh` starts Studio on it
- `check.sh` tries it with 2 cores and no internet, and says how long each kind of edit takes
- `site` is the page. `build.js` prepares the machine on Vercel and tries it, `api/start.js` starts one for the button

A visitor's Swift code can do anything on the machine it runs on. So each has one of their own, with no way out to the
internet and no secrets, which is gone after ten minutes. `STUDIO_HOST` tells Studio the machine's address: without it, it
answers on `localhost` only. With it Studio has no Ask, so no visitor's API key is ever on such a machine.

## How it gets on Vercel

Vercel is connected to this repository, with `playground/site` as the project's root directory. After a push to a branch
called `playground-…`:

1. GitHub makes the machine, tries it, and publishes it in the release called `playground` (`.github/workflows/playground.yml`)
2. Vercel waits for that, unpacks it in a sandbox, keeps a snapshot, and starts one to try it
3. The branch has its own address, which only the owner of the Vercel project can open

`main` has the public address, where the button starts nothing as long as this is a trial (`build.js`). Other branches
are not deployed.

To try the machine here:

```bash
docker build --platform linux/amd64 -f playground/Dockerfile -t letcad-playground .
docker export "$(docker create letcad-playground)" | gzip > machine.tar.gz
playground/check.sh machine.tar.gz
```

## Before it is for everybody

- The other examples, shown as ready-made models until the first edit
- A limit on how many machines one visitor, and all of them together, can start
- Hiding what makes no sense there: opening folders and the bending tests
- Ask, which needs a way to use a visitor's key without keeping it on the machine
