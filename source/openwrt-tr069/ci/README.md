# GitHub Actions workflow templates

The workflow files are versioned here as `ci/workflows/*.yml` because the
current GitHub OAuth token used to push this repository lacks the `workflow`
scope. To activate them on GitHub, copy them into `.github/workflows/` and push
with a token that has the `workflow` scope (or use the GitHub web UI):

```sh
mkdir -p .github/workflows
cp ci/workflows/*.yml .github/workflows/
git add .github/workflows && git commit -m "Enable GitHub Actions workflows"
git push
```
