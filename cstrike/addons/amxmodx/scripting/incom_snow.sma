#include <amxmodx>
#include <reapi>

new g_Intensity;
new bool:g_SnowOnMap;

public plugin_init()
{
    register_plugin("incom_snow", "1.1.0", "Tonitaga");
    g_Intensity = register_cvar("incom_snow_intensity", "3");
}

public plugin_cfg()
{
    server_cmd("exec ^"addons/amxmodx/configs/plugins/plugin-incom_snow.cfg^"");
    server_exec();

    // The engine gives map rain priority when choosing the weather for a client.
    if (rg_find_ent_by_class(-1, "env_rain") || rg_find_ent_by_class(-1, "func_rain"))
        return;

    g_SnowOnMap = rg_find_ent_by_class(-1, "env_snow") > 0
        || rg_find_ent_by_class(-1, "func_snow") > 0
        || rg_create_entity("env_snow", true) > 0;
}

public client_putinserver(id)
{
    if (g_SnowOnMap && !is_user_bot(id) && !is_user_hltv(id))
        client_cmd(id, "cl_weather %d", clamp(get_pcvar_num(g_Intensity), 0, 3));
}
