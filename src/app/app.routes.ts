import { Routes } from '@angular/router';
import { LandingComponent } from './pages/landing.component';
import { AuthComponent } from './pages/auth.component';
import { QuestionnaireComponent } from './pages/questionnaire.component';
import { MatchesComponent } from './pages/matches.component';
import { DashboardComponent } from './pages/dashboard.component';
import { AdminComponent } from './pages/admin.component';

export const routes: Routes = [
  { path: '', component: LandingComponent }, { path: 'login', component: AuthComponent, data: { mode: 'login' } },
  { path: 'signup', component: AuthComponent, data: { mode: 'signup' } }, { path: 'compatibility', component: QuestionnaireComponent },
  { path: 'matches', component: MatchesComponent }, { path: 'dashboard', component: DashboardComponent }, { path: 'admin', component: AdminComponent },
  { path: '**', redirectTo: '' }
];
