import { createContext, useContext, useEffect, useState, ReactNode } from 'react';
import { User, Session } from '@supabase/supabase-js';
import { supabase, isBackendConfigured } from '@/integrations/supabase/client';

type AppRole = 'admin' | 'sacco_manager' | 'driver' | 'passenger';

interface AuthContextType {
  user: User | null;
  session: Session | null;
  roles: AppRole[];
  loading: boolean;
  isAdmin: boolean;
  signIn: (email: string, password: string) => Promise<{ error: Error | null }>;
  signUp: (email: string, password: string, fullName: string) => Promise<{ error: Error | null }>;
  signOut: () => Promise<void>;
}

const AuthContext = createContext<AuthContextType | undefined>(undefined);

export const AuthProvider = ({ children }: { children: ReactNode }) => {
  const [user, setUser] = useState<User | null>(null);
  const [session, setSession] = useState<Session | null>(null);
  const [roles, setRoles] = useState<AppRole[]>([]);
  const [loading, setLoading] = useState(true);

  // Roles decide what the admin area shows, so "loading" stays true until they are in:
  // otherwise an admin opening /admin directly is sent away before their role arrives.
  const fetchRoles = async (userId: string) => {
    const { data } = await supabase
      .from('user_roles')
      .select('role')
      .eq('user_id', userId);
    setRoles(data ? data.map(r => r.role as AppRole) : []);
  };

  useEffect(() => {
    // No backend configured: run as a signed-out visitor (public screens only).
    if (!isBackendConfigured) {
      setLoading(false);
      return;
    }

    let active = true;
    let rolesFor: string | null = null;
    const apply = (session: Session | null) => {
      setSession(session);
      setUser(session?.user ?? null);
      if (!session?.user) {
        rolesFor = null;
        setRoles([]);
        setLoading(false);
        return;
      }
      // A token refresh for the same user keeps the roles already loaded, so the
      // admin screens don't blank out (and lose unsaved forms) every hour.
      if (rolesFor === session.user.id) return;
      rolesFor = session.user.id;
      setLoading(true);
      // Deferred: calling Supabase inside onAuthStateChange's callback can deadlock it.
      setTimeout(() => {
        fetchRoles(session.user.id)
          .catch(() => setRoles([]))
          .finally(() => { if (active) setLoading(false); });
      }, 0);
    };

    const { data: { subscription } } = supabase.auth.onAuthStateChange((_event, session) => apply(session));
    supabase.auth.getSession().then(({ data: { session } }) => apply(session));

    return () => { active = false; subscription.unsubscribe(); };
  }, []);

  const signIn = async (email: string, password: string) => {
    const { error } = await supabase.auth.signInWithPassword({ email, password });
    return { error: error as Error | null };
  };

  const signUp = async (email: string, password: string, fullName: string) => {
    const { error } = await supabase.auth.signUp({
      email,
      password,
      options: {
        data: { full_name: fullName },
        emailRedirectTo: window.location.origin,
      },
    });
    return { error: error as Error | null };
  };

  const signOut = async () => {
    await supabase.auth.signOut();
  };

  return (
    <AuthContext.Provider value={{
      user, session, roles, loading,
      isAdmin: roles.includes('admin'),
      signIn, signUp, signOut,
    }}>
      {children}
    </AuthContext.Provider>
  );
};

export const useAuth = () => {
  const context = useContext(AuthContext);
  if (!context) throw new Error('useAuth must be used within AuthProvider');
  return context;
};
