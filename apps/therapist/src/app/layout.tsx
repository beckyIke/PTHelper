import type { Metadata } from 'next';
import './styles.css';
export const dynamic='force-dynamic';
export const metadata:Metadata={title:'PTHelper · Therapist workspace',description:'PTHelper clinic workspace'};
export default function Layout({children}:{children:React.ReactNode}) {
  return <html lang="en"><body><a className="skip" href="#main">Skip to content</a>{children}</body></html>;
}
