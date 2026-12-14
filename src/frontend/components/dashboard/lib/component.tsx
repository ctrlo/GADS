import { Component } from "component";

import React from "react";
import ReactDOM from "react-dom/client";
import App from "./react/App";
import ApiClient from "./react/api";
import { ReactGridLayoutProps } from "react-grid-layout";

/**
 * DashboardComponent class that initializes the dashboard and renders the App component.
 */
export default class DashboardComponent extends Component {
    el: JQuery<HTMLElement>;
    gridConfig: ReactGridLayoutProps;

    /**
     * Create a DashboardComponent instance.
     * @param {HTMLElement} element The HTML element that this component will be attached to.
     */
    constructor(element: HTMLElement) {
        super(element);
        this.el = $(this.element);

        this.gridConfig = {
            cols: 2,
            margin: [32, 32],
            containerPadding: [0, 10],
            rowHeight: 80
        };

        this.initDashboard();
    }

    /**
     * Initialize the dashboard by rendering the App component with widgets and configurations.
     */
    initDashboard() {
        this.element.className = "";
        const widgetsEls = Array.prototype.slice.call(document.querySelectorAll("#ld-app > div"));
        const widgets = widgetsEls.map((el: HTMLElement) => ({
            html: el.innerHTML,
            config: JSON.parse(el.getAttribute("data-grid")!),
            type: el.getAttribute("data-widget-type")!
        }));
        const api = new ApiClient(this.element.getAttribute("data-dashboard-endpoint") || "");

        const root = ReactDOM.createRoot(this.element);

        root.render(
            <App
                widgets={widgets}
                dashboardId={this.element.getAttribute("data-dashboard-id") ?? undefined}
                currentId={this.element.getAttribute("data-current-id") ? Number(this.element.getAttribute("data-current-id")) : null}
                currentDashboard={JSON.parse(this.element.getAttribute("data-current-dashboard") || "{}")}
                readOnly={this.element.getAttribute("data-dashboard-read-only") === "true"}
                hideMenu={this.element.getAttribute("data-dashboard-hide-menu") === "true"}
                includeH1={this.element.getAttribute("data-dashboard-include-h1") === "true"}
                noDownload={this.element.getAttribute("data-dashboard-no-download") === "true"}
                api={api}
                widgetTypes={JSON.parse(this.element.getAttribute("data-widget-types") || "[]")}
                dashboards={JSON.parse(this.element.getAttribute("data-dashboards") || "[]")}
                gridConfig={this.gridConfig} />
        );
    }
}
