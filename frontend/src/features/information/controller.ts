import { useNavigate } from 'react-router';
export function useInformationController() {
  const navigate = useNavigate();
  return { goBack: () => (window.history.state?.idx > 0 ? navigate(-1) : navigate('/')) };
}
