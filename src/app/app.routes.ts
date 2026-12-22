import { Routes } from '@angular/router';
import { LandingComponent } from './pages/landing.component';
import { AuthComponent } from './pages/auth.component';
import { QuestionnaireComponent } from './pages/questionnaire.component';
import { MatchesComponent } from './pages/matches.component';
import { DashboardComponent } from './pages/dashboard.component';
import { AdminComponent } from './pages/admin.component';
export const routes: Routes = [
  {path:'',component:LandingComponent}, {path:'login',component:AuthComponent,data:{mode:'login'}},
  {path:'signup',component:AuthComponent,data:{mode:'signup'}}, {path:'compatibility',component:QuestionnaireComponent},
  {path:'matches',component:MatchesComponent}, {path:'dashboard',component:DashboardComponent}, {path:'admin',component:AdminComponent},
  {path:'app',redirectTo:'',pathMatch:'full'}, {path:'app/index.html',redirectTo:''},
  {path:'app/login.html',redirectTo:'login'}, {path:'app/signup.html',redirectTo:'signup'},
  {path:'app/dashboard.html',redirectTo:'dashboard'}, {path:'app/admin.html',redirectTo:'admin'},
  {path:'app/matches.html',redirectTo:'matches'}, {path:'app/team_fit.html',redirectTo:'dashboard'},
  {path:'dating',redirectTo:'compatibility',pathMatch:'full'}, {path:'dating/index.html',redirectTo:'compatibility'},
  {path:'dating/login.html',redirectTo:'login'}, {path:'dating/signup.html',redirectTo:'signup'}, {path:'dating/matches.html',redirectTo:'matches'},
  {path:'**',redirectTo:''}
];
