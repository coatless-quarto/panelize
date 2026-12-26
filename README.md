# panelize: Tabset Code Cells in Quarto <picture><source media="(prefers-color-scheme: dark)" srcset="docs/panelize-animated-logo-dark.svg"><img src="docs/panelize-animated-logo.svg" align ="right" alt="" width ="150"/></picture>

`panelize` lets readers run the code behind your results. A button above a result turns it into a cell they can change and run, and then brings the result back. You can also show results and their source in tabs. Your cells stay as they are. You only wrap them in a block.

[![Watch the panelize trailer on YouTube. One browser window shows a finished plot with a Try it button, the other the cell it turns into.](docs/panelize-trailer.jpg)](https://youtu.be/vEEmCSy3MbY)

## Install

Open a terminal in the folder of your document or project and run:

```bash
quarto add coatless-quarto/panelize
```

For cells that readers can run, install the extension for your language too:

```bash
quarto add coatless/quarto-webr       # for R
quarto add coatless-quarto/pyodide    # for Python
```

This puts the extensions in the `_extensions` folder. If you use version control, commit that folder too.

## Use

Name the filters in the header of your document, with `panelize` first:

```yaml
filters:
  - panelize
  - webr      # for R
  - pyodide   # for Python
```

Then wrap your cells in a block:

````md
::: {.to-webr}
```{r}
plot(cars)
```
:::
````

| Block         | Readers see                         | Use it to                         |
|---------------|-------------------------------------|-----------------------------------|
| `.to-webr`    | The result, with a button to try it | Let readers run your R code.      |
| `.to-pyodide` | The result, with a button to try it | Let readers run your Python code. |
| `.to-source`  | Result and Source tabs              | Show how you wrote a cell.        |

A block can hold several cells and text. Interactive cells take over the caption, the figure size and options of your cell, and you can [name the button or show tabs instead](https://quarto.thecoatlessprofessor.com/panelize/qpanelize-options.html).

## Acknowledgements

Thanks to [@mcanouil](https://github.com/mcanouil) and [@cscheid](https://github.com/cscheid) who provided great insight into approaching this problem by re-orienting it in a way that is more managable. Please see the [full discussion](https://github.com/quarto-dev/quarto-cli/discussions/9646).

## Learn more

- [Documentation](https://quarto.thecoatlessprofessor.com/panelize/)
- [Release notes](https://quarto.thecoatlessprofessor.com/panelize/qpanelize-release-notes.html)
- [Blog posts](https://blog.thecoatlessprofessor.com/projects/panelize/)
- Discuss on [Mastodon](https://mastodon.social/@coatless/112591775123738084), [Bluesky](https://bsky.app/profile/coatless.bsky.social/post/3kuktfl3cyd27) or [X](https://x.com/axiomsofxyz/status/1800107935496045031)

## License

panelize is licensed under AGPL-3.0-or-later with an exception: what you write and render with panelize stays yours, along with the output, under any terms you like. See [LICENSE](LICENSE) and [LICENSE-EXCEPTION.md](LICENSE-EXCEPTION.md).
