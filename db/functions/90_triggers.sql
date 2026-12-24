CREATE TRIGGER tr_game_history_insert BEFORE INSERT ON public.games FOR EACH ROW EXECUTE FUNCTION public._api_track_new_game_time();

CREATE TRIGGER tr_game_record_winner AFTER INSERT OR DELETE OR UPDATE ON public.player_cards FOR EACH ROW EXECUTE FUNCTION public._api_record_game_winner();

CREATE TRIGGER tr_game_turn_clock_start AFTER UPDATE OF move_status ON public.games FOR EACH ROW EXECUTE FUNCTION public._api_initialize_game_turn_clock();

CREATE TRIGGER track_stable_entry BEFORE INSERT OR UPDATE ON public.player_cards FOR EACH ROW EXECUTE FUNCTION public._game_track_stable_entry();
