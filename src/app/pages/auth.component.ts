import { Component, inject } from '@angular/core';
import { FormsModule } from '@angular/forms';
import { ActivatedRoute, Router, RouterLink } from '@angular/router';
import { MutariService } from '../services/mutari.service';

@Component({ standalone: true, imports: [FormsModule, RouterLink], template: `
<main class="container narrow"><a routerLink="/">← Inicio</a><section class="card form-card">
<h1>{{ signup ? 'Crear cuenta' : 'Iniciar sesión' }}</h1>
<form (ngSubmit)="submit()">
@if (signup) { <label>Nombre <input class="input" name="name" [(ngModel)]="name" required></label> }
<label>Correo <input class="input" name="email" type="email" [(ngModel)]="email" autocomplete="email" required></label>
<label>Contraseña <input class="input" name="password" type="password" [(ngModel)]="password" [attr.autocomplete]="signup ? 'new-password' : 'current-password'" minlength="6" required></label>
<button class="btn" [disabled]="busy">{{ signup ? 'Registrarme' : 'Entrar' }}</button></form>
@if (message) { <p role="status">{{ message }}</p> }
<p><a [routerLink]="signup ? '/login' : '/signup'" [queryParams]="route.snapshot.queryParams">{{ signup ? 'Ya tengo cuenta' : 'Crear cuenta' }}</a></p>
</section></main>` })
export class AuthComponent {
  readonly route = inject(ActivatedRoute); private readonly router = inject(Router); private readonly api = inject(MutariService);
  get signup() { return this.route.snapshot.data['mode'] === 'signup'; }
  name = ''; email = ''; password = ''; message = ''; busy = false;
  async submit() { this.busy = true; this.message = ''; try {
    if (this.signup) {
      const next = this.route.snapshot.queryParamMap.get('next');
      const invite = next?.startsWith('/admin?') ? new URLSearchParams(next.split('?')[1]).get('invite') : null;
      const redirect = invite ? `/app/admin.html?invite=${encodeURIComponent(invite)}` : '/dating/index.html';
      const { data, error } = await this.api.supabase().auth.signUp({ email: this.email, password: this.password, options: { data: { name: this.name }, emailRedirectTo: `${location.origin}${redirect}` } });
      if (error) throw error;
      if (!data.session) { this.message = 'Revisa tu correo para confirmar tu cuenta.'; return; }
    } else { const { error } = await this.api.supabase().auth.signInWithPassword({ email: this.email, password: this.password }); if (error) throw error; }
    const next = this.route.snapshot.queryParamMap.get('next');
    await this.router.navigateByUrl(next?.startsWith('/') && !next.startsWith('//') ? next : '/dashboard');
  } catch (error) { this.message = error instanceof Error ? error.message : 'No fue posible acceder.'; } finally { this.busy = false; } }
}
