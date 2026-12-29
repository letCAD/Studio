# The online playground, a trial

Studio in the browser, with nothing to install: a page with the examples. Opening one starts a small Linux
machine for that visitor on [Vercel Sandbox](https://vercel.com/docs/sandbox/concepts), with all of Studio on it, so
the model and the code both change each other as they do on your own computer.

- `Dockerfile` makes the machine: Swift, Studio, and the examples already compiled, each opened once by `warm.sh`
- `start.sh` starts Studio on it, with one example open
- `check.sh` tries the cube on it with 2 cores and no internet, and says how long each kind of edit takes
- `site` is the page. `build.js` prepares the machine on Vercel and tries it, `api/start.js` starts one for
  an example, and `api/stop.js` stops it when its visitor leaves

A visitor's Swift code can do anything on the machine it runs on. So each has one of their own, with no way out to the
internet and no secrets, which is gone after ten minutes. `STUDIO_HOST` tells Studio the machine's address: without it, it
answers on `localhost` only. With it Studio has no Ask, so no visitor's API key is ever on such a machine.

## How it gets on Vercel

Vercel is connected to this repository, with `playground/site` as the project's root directory. On a branch called
`playground-…`, after a commit:

1. `make playground` makes the machine on your computer, and publishes it in the release called `playground`, in a file
   named after the commit. It needs Apple's [container](https://github.com/apple/container/releases), and `gh`, signed in. The
   machine is for arm64, as a Mac is, so nothing is emulated
2. Push. Vercel takes the file of that commit, unpacks it in a sandbox, keeps a snapshot, and starts one to try it. If you
   push first, it waits 25 minutes for the file
3. The branch has its own address, which only the owner of the Vercel project can open

Each push needs the file of its last commit, also when only the page changed.

`main` has the public address, where no machine starts as long as this is a trial (`build.js`). Other branches
are not deployed.

To try the machine yourself, with Docker on Linux for arm64:

```bash
docker build --platform linux/arm64 -f playground/Dockerfile -t letcad-playground .
docker export "$(docker create letcad-playground)" | gzip > machine.tar.gz
playground/check.sh machine.tar.gz
```

## Before it is for everybody

- The examples shown as ready-made models, with a machine only from the first edit
- A limit on how many machines one visitor, and all of them together, can start
- Hiding what makes no sense there: opening folders and the bending tests
- Ask, which needs a way to use a visitor's key without keeping it on the machine
