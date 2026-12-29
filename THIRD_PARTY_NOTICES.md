# Third-party dependencies

Mutari's source code is licensed under the ISC license in [LICENSE](LICENSE).
The project uses third-party packages listed in `package.json` and `package-lock.json`.
They retain their own copyright and license terms; the ISC license does not replace them.
The package source code is installed separately by `npm ci` and is not included in the source ZIP.

Direct dependencies include:

| Package | License | Source |
| --- | --- | --- |
| Angular framework and CLI packages | MIT | https://github.com/angular/angular and https://github.com/angular/angular-cli |
| Supabase JavaScript client | MIT | https://github.com/supabase/supabase-js |
| RxJS | Apache-2.0 | https://github.com/ReactiveX/rxjs |
| tslib | 0BSD | https://github.com/microsoft/tslib |
| zone.js | MIT | https://github.com/angular/angular |
| TypeScript | Apache-2.0 | https://github.com/microsoft/TypeScript |
| Node.js type declarations | MIT | https://github.com/DefinitelyTyped/DefinitelyTyped |

For the versions resolved by npm, see `package-lock.json` and the license files in
each installed package. `npm run build` extracts the notices for dependencies bundled
into the application and copies them to `dist/mutari-web/browser/third-party-licenses.txt`,
which the published site links to. Transitive dependencies retain their own licenses.
