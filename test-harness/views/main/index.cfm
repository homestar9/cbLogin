<cfoutput>
Module Tester #getSystemSetting( "APPNAME", "Unknown" )#

<cfdump var="#controller.getModuleService().getLoadedModules()#"/>

<cfdump var="#rc#" top="3" />
</cfoutput>