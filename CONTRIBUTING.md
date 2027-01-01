# Contributing

Reso is developed by one person. Reports and fixes are welcome.

## Reporting a bug or suggesting an idea

Open an [issue](https://github.com/nhurstel/Reso/issues/new/choose). Security vulnerabilities are reported privately: see [SECURITY.md](SECURITY.md).

## Submitting a change

For a new feature, open an issue first. Agreeing on the principle avoids wasted work.

1. Fork the repository, then create a branch from `main`.
2. Set up the project: see [Building](docs/development.md#building).
3. Add a test for each fix, then run [the whole suite](docs/development.md#tests).
4. Add the change to the “Unreleased” section of [CHANGELOG.md](CHANGELOG.md), if users can see it.
5. Open a pull request.

## Conventions

| Topic | Rule |
|---|---|
| Language | English everywhere. Each text of the app also has a French translation: see [Translations](docs/development.md#translations) |
| Commit message | Imperative verb, effect of the change: “Fix the import of a profile without DNS” |
| App texts | Impersonal, 20 words at most. Button: verb |
| Interface | Components from `Reso/Theme/`. Color reserved for states, always with a symbol and a text |
| System commands | Escaped arguments, never assembled directly into a command |
| Xcode project | Edit `project.yml`, then run `xcodegen generate` |

Contributions are published under the [MIT License](LICENSE) of the project.
