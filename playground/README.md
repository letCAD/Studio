# The online playground, a trial

Studio in the browser, with nothing to install: a page with one example, the cube. **Edit the cube** starts a small Linux
machine for that visitor on [Vercel Sandbox](https://vercel.com/docs/sandbox/concepts), with all of Studio on it, so
the model and the code both change each other as they do on your own computer.

- `Dockerfile` makes the machine's image: Swift, Studio, and the cube already compiled
- `site` is the page, and `api/start.js`, which starts a machine and answers with its address
- `check.sh` tries the image with 2 cores and no internet, and says how long each kind of edit takes

A visitor's Swift code can do anything on the machine it runs on. So each has one of their own, with no way out to the
internet and no secrets, which is gone after ten minutes. `STUDIO_HOST` tells Studio the machine's address: without it, it
answers on `localhost` only.

`.github/workflows/playground.yml` makes and checks the image after each push to `playground-trial`. With a Vercel token in
the repository's secret `VERCEL_TOKEN` it also puts it all on Vercel, as a preview.

To try the image here:

```bash
docker build --platform linux/amd64 -f playground/Dockerfile -t letcad-playground .
playground/check.sh letcad-playground
```

## Before it is for everybody

- The other examples, shown as ready-made models until the first edit
- A limit on how many machines one visitor, and all of them together, can start
- Hiding what makes no sense there: opening folders, Ask, and the bending tests
