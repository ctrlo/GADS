/* eslint-disable @stylistic/semi */
import React, { useEffect } from "react";
import Modal, { Styles } from "react-modal";
import { Modal as Mdl, ModalHeader, ModalBody, ModalFooter } from "react-bootstrap";
import { AppModalProps } from "../types";

/**
 * Create a modal based on the type of modal
 * @param props The modal props
 * @param modalStyle The modal style
 * @returns The JSX element
 */
function modalFactory(props: AppModalProps, modalStyle: Styles) {
    if (props.modalType === "notice") {
        return (<Modal
            isOpen={props.editModalOpen}
            onRequestClose={props.closeModal}
            style={modalStyle}
            shouldCloseOnOverlayClick={true}
            contentLabel="Edit Modal"
            ariaHideApp={!window.test}
        >
            <div className='modal-header d-flex justify-content-between align-items-center'>
                <div className='modal-header__content'>
                    <h3 className='modal-title'>Edit widget</h3>
                </div>
                <button className='btn close' onClick={props.closeModal}><span aria-hidden='true' className='hidden'>Close</span></button>
            </div>
            <div className="modal-body">
                {props.editError
                    && <p className="alert alert-danger">{props.editError}</p>}
                {props.loadingEditHtml
                    ? <span className='ld-modal__loading'>Loading...</span> : <div ref={props.formRef} dangerouslySetInnerHTML={{ __html: props.editHtml! }} />}
            </div>
            <div className='modal-footer'>
                <div className='modal-footer__left'>
                    <button className="btn btn-cancel" onClick={props.deleteActiveWidget}>Delete</button>
                </div>
                <div className='modal-footer__right'>
                    <button className="btn btn-primary" onClick={props.saveActiveWidget}>Save</button>
                </div>
            </div>
        </Modal>);
    } else {
        return (<Mdl show={props.editModalOpen} className="edit-widget-modal">
            <ModalHeader>
                <div className='modal-header__content'>
                    <h3 className='modal-title'>Edit widget</h3>
                </div>
                <button className='btn close' onClick={props.closeModal}><span aria-hidden='true' className='hidden'>Close</span></button>
            </ModalHeader>
            <ModalBody>
                {props.editError
                    && <p className="alert alert-danger">{props.editError}</p>}
                {props.loadingEditHtml
                    ? <span className='ld-modal__loading'>Loading...</span> : <div ref={props.formRef} dangerouslySetInnerHTML={{ __html: props.editHtml ?? "" }} />}
            </ModalBody>
            <ModalFooter>
                <div className='modal-footer__left'>
                    <button className="btn btn-cancel" onClick={props.deleteActiveWidget}>Delete</button>
                </div>
                <div className='modal-footer__right'>
                    <button className="btn btn-primary" onClick={props.saveActiveWidget}>Save</button>
                </div>
            </ModalFooter>
        </Mdl>)
    }
}

/**
 * Edit modal component
 * @param {AppModalProps} props - The modal props
 * @returns {React.JSX.Element} The rendered modal component
 */
export default function EditModal({ editModalOpen, closeModal, editError, loadingEditHtml, editHtml, formRef, deleteActiveWidget, saveActiveWidget, modalType }: AppModalProps): React.JSX.Element {
    const modalStyle: Styles = {
        content: {
            minWidth: "350px",
            maxWidth: "80vw",
            maxHeight: "90vh",
            top: "50%",
            left: "50%",
            right: "auto",
            bottom: "auto",
            marginRight: "-50%",
            transform: "translate(-50%, -50%)",
            msTransform: "translate(-50%, -50%)",
            padding: "2rem 1.5rem"
        },
        overlay: {
            zIndex: 1030,
            background: "rgba(0, 0, 0, .15)"
        }
    };

    useEffect(() => {
        Modal.setAppElement("#ld-app");
    }, []);

    return modalFactory({ editModalOpen, closeModal, editError, loadingEditHtml, editHtml, formRef, deleteActiveWidget, saveActiveWidget, modalType }, modalStyle)
}
