import { Component } from '@angular/core';
import { RouterOutlet } from '@angular/router';

@Component({
  selector: 'app-root',
  imports: [RouterOutlet],
  template: `<router-outlet />
    <footer class="license-footer">
      <a href="/project-license.txt">Licencia del proyecto</a>
      <a href="/third-party-licenses.txt">Licencias de terceros</a>
    </footer>`,
})
export class AppComponent {}
