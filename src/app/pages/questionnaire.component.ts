import { Component, inject, OnInit } from '@angular/core';
import { FormsModule } from '@angular/forms';
import { ActivatedRoute, RouterLink } from '@angular/router';
import { MutariService } from '../services/mutari.service';
import { hasCompleteAnswers } from './questionnaire-validation';
interface Question { id: number; question_text: string; mcp_blocks: { name: string } | null; }
@Component({ standalone: true, imports: [FormsModule, RouterLink], template: `
<main class="container"><nav class="nav"><a routerLink="/" class="logo">◈ Mutari</a><a routerLink="/matches">Ver coincidencias</a></nav>
<h1>Cuestionario de compatibilidad</h1>@if (joined) { <p role="status">Invitación aceptada. Completa el cuestionario para aparecer como candidato.</p> }<p class="muted">Responde las 64 preguntas para calcular tu perfil.</p>
@if (error) { <p class="error" role="alert">{{ error }}</p> }
@if (!questions.length && !error) { <p>Cargando preguntas…</p> }
<form (ngSubmit)="submit()">@for (q of questions; track q.id; let i = $index) {
<section class="card question"><p class="muted">{{ q.mcp_blocks?.name }} · {{ i + 1 }} / {{ questions.length }}</p><p>{{ q.question_text }}</p>
<label>Respuesta <select class="input" [name]="'q' + q.id" [(ngModel)]="answers[q.id]" required><option [ngValue]="undefined">Selecciona una respuesta</option><option [ngValue]="0">Totalmente en desacuerdo</option><option [ngValue]="0.25">En desacuerdo</option><option [ngValue]="0.5">Neutral</option><option [ngValue]="0.75">De acuerdo</option><option [ngValue]="1">Totalmente de acuerdo</option></select></label></section> }
@if (questions.length) { <button class="btn" [disabled]="busy">Guardar respuestas</button> } </form>
@if (saved) { <p role="status">Respuestas guardadas. <a routerLink="/matches">Ver coincidencias</a></p> }</main>` })
export class QuestionnaireComponent implements OnInit {
 private api = inject(MutariService); joined = inject(ActivatedRoute).snapshot.queryParamMap.get('joined') === '1'; questions: Question[] = []; answers: Record<number, number | undefined> = {}; error = ''; saved = false; busy = false;
 async ngOnInit() { try { const result = await this.api.json<{questions: Question[]}>('mcp', '/questions'); this.questions = result.questions; } catch (e) { this.error = e instanceof Error ? e.message : 'No se pudieron cargar las preguntas.'; } }
 async submit() { this.error = ''; this.saved = false; if (!await this.api.signedIn()) { this.error = 'Inicia sesión antes de guardar tus respuestas.'; return; } if (!hasCompleteAnswers(this.questions, this.answers)) { this.error = 'Responde todas las preguntas.'; return; } this.busy = true; try { await this.api.json('mcp', '/answers', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ answers: this.questions.map(q => ({ question_id: q.id, value: this.answers[q.id] })) }) }); this.saved = true; } catch (e) { this.error = e instanceof Error ? e.message : 'No se pudieron guardar las respuestas.'; } finally { this.busy = false; } }
}
